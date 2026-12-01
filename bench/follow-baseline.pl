#!/usr/bin/env perl
use v5.20;
use warnings;
use FindBin;
use lib "$FindBin::Bin/../lib";
use File::Spec;
use File::Temp qw(tempfile);
use Time::HiRes qw(clock_gettime CLOCK_MONOTONIC);
use JSON::PP;
use LogScope::Analyzer;
use LogScope::Reporter qw(render);

# A bemenetet az időmérés előtt állítjuk elő. Ugyanaz az IP-cím minden ismétlődéskor másik másodpercben szerepel.
my $entries = shift // 120_000;
die "Usage: perl bench/follow-baseline.pl [positive entry count]\n"
    if @ARGV || $entries !~ /\A[1-9][0-9]*\z/;
my ($log) = tempfile(UNLINK => 1);
binmode $log, ':raw';
for my $i (0 .. $entries - 1) {
    my $ip = $i % 4096;
    my @t = gmtime(1796083200 + int($i / 100));
    my $month = (qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec))[$t[4]];
    printf {$log} qq{10.0.%d.%d - - [%02d/%s/%04d:%02d:%02d:%02d +0000] "GET /item/%d HTTP/1.1" %d 512 "-" "benchmark"\n},
        int($ip / 256), $ip % 256, $t[3], $month, $t[5]+1900, @t[2,1,0],
        $i % 1000, $i % 100 == 0 ? 503 : 200 or die "Write fixture: $!";
}
seek $log, 0, 0 or die "Rewind fixture: $!";

sub now { clock_gettime(CLOCK_MONOTONIC) }
sub peak_rss_bytes {
    if ($^O eq 'linux') {
        open my $status, '<', '/proc/self/status' or die $!;
        while (<$status>) { return 1024 * $1 if /^VmHWM:\s+(\d+)\s+kB/ }
    } elsif ($^O eq 'MSWin32') {
        my $peak = qx{powershell.exe -NoProfile -Command "(Get-Process -Id $$).PeakWorkingSet64"};
        return 0 + $1 if !$? && $peak =~ /\A\s*(\d+)\s*\z/;
    }
    return undef;
}

my $start = now();
my $analyzer = LogScope::Analyzer->new;
my $db_path = File::Spec->catfile("$analyzer->{dir}", 'traffic.sqlite');
my (@checkpoints, $report);
my $n = 0;
while (my $line = <$log>) {
    $analyzer->ingest($line);
    ++$n;
    next unless $n % 20_000 == 0 || $n == $entries;
    my $before = now();
    $report = $analyzer->report;
    $report->{duration_seconds} = $before - $start;
    render($report, 'text');
    push @checkpoints, {
        entries => $n, report_seconds => 0 + sprintf('%.6f', now() - $before),
        database_bytes => 0 + (-s $db_path // die "Cannot measure $db_path: $!"),
    };
}
my $elapsed = now() - $start;
print JSON::PP->new->canonical->pretty->encode({
    perl => "$^V", sqlite => scalar $analyzer->{db}->selectrow_array('SELECT sqlite_version()'), os => $^O,
    elapsed_seconds => 0 + sprintf('%.6f', $elapsed), peak_rss_bytes => peak_rss_bytes(),
    summary => $report->{summary}, checkpoints => \@checkpoints,
});

