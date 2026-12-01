use v5.20;
use warnings;
use Test2::V0;
use JSON::PP qw(decode_json);

open my $run, '-|', $^X, 'bench/follow-baseline.pl', '120000' or die $!;
my $result = decode_json(do { local $/; <$run> });
ok close($run), 'benchmark exits cleanly';
is $result->{summary}, {
    lines => 120000, requests => 120000, malformed => 0, filtered => 0,
    unique_ips => 4096, bytes => 61440000, client_errors => 0, server_errors => 1200,
}, 'exact totals across 120,000 lines and twelve transaction boundaries';
is [map { $_->{entries} } @{$result->{checkpoints}}], [map { 20000 * $_ } 1..6],
    'six reports over growing history';
ok $result->{checkpoints}[-1]{database_bytes} > 0, 'measured a physical database';
done_testing;

