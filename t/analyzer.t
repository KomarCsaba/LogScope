use v5.20;
use warnings;
use Test2::V0;
use LogScope::Analyzer;
my $analyzer =
    LogScope::Analyzer->new( from => '2026-12-01', to => '2026-12-01', method => 'GET', top => 1 );
open my $fh, '<', 'sample_data/access.log' or die $!;
$analyzer->ingest($_) while <$fh>;
my $report = $analyzer->report;
is $report->{summary},
    {
    lines         => 9,
    malformed     => 1,
    filtered      => 4,
    requests      => 4,
    bytes         => 2441,
    client_errors => 0,
    server_errors => 2,
    unique_ips    => 2
    },
    'filters and totals reconcile';
is $report->{hours_utc}[0],   4,                                        'filtered hourly traffic';
is $report->{rankings}{urls}, [ { label => '/checkout', count => 2 } ], 'top N';
is $report->{rankings}{error_urls}, [ { label => '/checkout', count => 2 } ], 'both 5xx statuses';
is $report->{rankings}{ips}[0]{label}, '192.0.2.10', 'ties ordered by label';
done_testing;
