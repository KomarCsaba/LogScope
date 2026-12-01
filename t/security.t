use v5.20;
use warnings;
use Test2::V0;
use LogScope::Analyzer;

sub analyse {
    my (@seconds) = @_;
    my $analyzer = LogScope::Analyzer->new( window => 10, burst => 3, requests => 3, auth => 3 );
    for my $i ( 0 .. $#seconds ) {
        my $status = ( 401, 403, 401, 200 )[$i];
        $analyzer->ingest(
            sprintf
                '192.0.2.2 - - [01/Dec/2026:00:00:%02d +0000] "POST /login HTTP/1.1" %d 20 "-" "-"',
            $seconds[$i], $status
        );
    }
    return $analyzer->report->{alerts};
}
my $at_threshold = analyse( 9, 0, 9 );
is $at_threshold->{burst}, [ { label => '192.0.2.2', count => 3 } ],
    'unordered events and equal timestamps';
is $at_threshold->{auth},   $at_threshold->{burst}, 'mixed 401/403 hits at threshold';
is $at_threshold->{volume}, [],                     'volume must exceed threshold';
my $outside_window = analyse( 10, 0, 0, 30 );
is $outside_window->{burst},            [], 'left endpoint excluded';
is $outside_window->{volume}[0]{count}, 4,  'volume exceeds threshold';
done_testing;
