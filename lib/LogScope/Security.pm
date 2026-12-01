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

    # A 12. másodpercnél végződő tízmásodperces ablak a 3. másodperctől a 12.-ig tart, mindkét határt beleértve.
    # A RANGE az eltelt másodperceket méri akkor is, ha egyes másodpercekhez nincs bejegyzés.
    # A MAX kliensenként egyetlen csúcsértéket ad az átfedő ablakokból, a bemeneti fájlok sorrendjétől függetlenül.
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
