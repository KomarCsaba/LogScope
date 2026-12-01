package LogScope::Security;
use v5.20;
use warnings;
use Exporter 'import';
our @EXPORT_OK = qw(activity_report);

sub activity_report {
    my ( $db, $opts ) = @_;
    my %alerts;
    for my $rule (
        [ volume => 'requests', '>',  $opts->{requests} ],
        [ auth   => 'denied',   '>=', $opts->{auth} ]
        )
    {
        my ( $name, $column, $comparison, $limit ) = @$rule;
        $alerts{$name} = $db->selectall_arrayref(
            qq{
            SELECT ip AS label, $column AS count FROM clients
            WHERE $column $comparison ? ORDER BY count DESC, ip LIMIT ?
        }, { Slice => {} }, $limit, $opts->{top}
        );
    }

    # A ten-second window ending at second 12 includes seconds 3 through 12.
    # RANGE measures elapsed seconds even when buckets are missing. MAX keeps
    # one peak per client across overlapping windows and unordered input files.
    my $preceding = int( $opts->{window} ) - 1;
    $alerts{burst} = $db->selectall_arrayref(
        qq{
        WITH rolling AS (
            SELECT ip, SUM(n) OVER (
                PARTITION BY ip ORDER BY stamp
                RANGE BETWEEN $preceding PRECEDING AND CURRENT ROW
            ) AS hits FROM seconds
        )
        SELECT ip AS label, MAX(hits) AS count FROM rolling GROUP BY ip
        HAVING MAX(hits) >= CAST(? AS INTEGER)
        ORDER BY count DESC, ip LIMIT ?
    }, { Slice => {} }, $opts->{burst}, $opts->{top}
    );
    return \%alerts;
}
1;
