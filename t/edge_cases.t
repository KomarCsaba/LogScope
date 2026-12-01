use v5.20;
use warnings;
use Test2::V0;
use File::Temp qw(tempfile);
use Encode qw(encode decode);
use JSON::PP qw(decode_json);
use LogScope::Analyzer;
use LogScope::Parser qw(parse_line);
use LogScope::Reporter ();

sub entry {
    my ($target, $stamp) = @_;
    $stamp //= '01/Dec/2026:00:00:00 +0000';
    return qq{192.0.2.9 - - [$stamp] "GET $target HTTP/1.1" 200 1 "-" "agent"\n};
}

my $a = LogScope::Analyzer->new;
my $large = '/' . ('a' x 262144);
$a->ingest(entry($large));
$a->ingest(entry('/') =~ s/"agent"\n\z/'"' . ('b' x 262144)/er);
$a->ingest(entry('/after'));
my $report = $a->report;
is $report->{summary}{requests}, 2, 'accept long target and resume after malformed record';
is $report->{summary}{malformed}, 1, 'count unterminated 256 KiB field';
is $report->{rankings}{urls}[0]{label}, $large, 'long target survives aggregation';

my @epochs = map { parse_line(entry('/', $_))->{epoch} }
    ('01/Dec/2026:00:00:00 +0000', '01/Dec/2026:05:45:00 +0545',
     '30/Nov/2026:20:30:00 -0330', '01/Dec/2026:14:00:00 +1400');
is \@epochs, [($epochs[0]) x 4], 'four offsets represent the same UTC instant';

my @formulas = ('=1+1', '+42', '-2', '@SUM(1,2)', "\x{ff1d}2", "\x{feff}=3");
my $unicode = "/caf\x{e9}/\x{1f680},data";
my ($file, $path) = tempfile(UNLINK => 1);
binmode $file, ':raw';
print {$file} encode('UTF-8', entry($_)) for (@formulas, $unicode);
close $file or die $!;
sub export_cli {
    my ($format) = @_;
    open my $pipe, '-|', $^X, 'bin/logscope', '--input', $path, '--format', $format or die $!;
    binmode $pipe, ':raw';
    my $bytes = do { local $/; <$pipe> };
    ok close($pipe), "$format export exits cleanly";
    return $bytes;
}
my $csv = decode('UTF-8', export_cli('csv'));
for my $target (@formulas) {
    like $csv, qr/"urls","'\Q$target\E","1"/, 'formula-like target prefixed in CSV';
}
like $csv, qr/"urls","\Q$unicode\E","1"/, 'preserve Unicode and comma in ordinary CSV target';
my $json = decode_json(export_cli('json'));
is [sort map { $_->{label} } @{$json->{rankings}{urls}}], [sort (@formulas, $unicode)],
    'JSON preserves original Unicode and formula-like targets';
for my $prefix ("\t", "\r", "\n", "   =") {
    is LogScope::Reporter::csv_field($prefix . '1'), qq{"'$prefix} . '1"', 'guard whitespace prefixes';
}
is LogScope::Reporter::csv_field('=a,"b"'), q{"'=a,""b"""}, 'escape embedded quotes after prefixing';
done_testing;

