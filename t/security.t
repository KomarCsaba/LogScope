use v5.20;
use warnings;
use Test2::V0;
use LogScope::Analyzer;
sub analyse {
    my (@seconds) = @_;
    my $a = LogScope::Analyzer->new(window=>10, burst=>3, requests=>3, auth=>3);
    for my $i (0..$#seconds) {
        my $status = (401,403,401,200)[$i];
        $a->ingest(sprintf '192.0.2.2 - - [01/Dec/2026:00:00:%02d +0000] "POST /login HTTP/1.1" %d 20 "-" "-"', $seconds[$i], $status);
    }
    return $a->report->{alerts};
}
my $at = analyse(9,0,9);
is $at->{burst}, [{label=>'192.0.2.2',count=>3}], 'unordered events and equal timestamps';
is $at->{auth}, $at->{burst}, 'mixed 401/403 hits at threshold';
is $at->{volume}, [], 'volume must exceed threshold';
my $beyond = analyse(10,0,0,30);
is $beyond->{burst}, [], 'left endpoint excluded';
is $beyond->{volume}[0]{count}, 4, 'volume exceeds threshold';
done_testing;
