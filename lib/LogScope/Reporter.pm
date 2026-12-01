package LogScope::Reporter;
use v5.20;
use warnings;
use Exporter 'import';
use JSON::PP;
our @EXPORT_OK = qw(render);

my @metrics = (
    [lines=>'Lines read'], [malformed=>'Malformed lines'], [filtered=>'Filtered lines'],
    [requests=>'Total requests'], [unique_ips=>'Unique IPs'], [bytes=>'Transferred bytes'],
    [client_errors=>'Client errors (4xx)'], [server_errors=>'Server errors (5xx)'],
);
sub sections {
    my ($r) = @_;
    my $s = $r->{settings};
    return (
        ['urls', 'Top requested URLs', $r->{rankings}{urls}],
        ['ips', 'Most active IPs', $r->{rankings}{ips}],
        ['error_urls', 'URLs returning 5xx', $r->{rankings}{error_urls}],
        ['hours_utc', 'Requests by hour (UTC)', [
            map { +{label=>sprintf('%02d:00', $_), count=>$r->{hours_utc}[$_]} } 0..23
        ]],
        ['volume', "IPs above $s->{requests} requests", $r->{alerts}{volume}],
        ['auth', "IPs with at least $s->{auth} responses of 401/403", $r->{alerts}{auth}],
        ['burst', "IPs with at least $s->{burst} requests in $s->{window}s (peak count)", $r->{alerts}{burst}],
    );
}

sub csv_field {
    my ($value) = @_;
    $value =~ s/"/""/g;
    return qq{"$value"};
}

sub render {
    my ($r, $format) = @_;
    return JSON::PP->new->canonical->pretty->encode($r) if $format eq 'json';
    if ($format eq 'csv') {
        my @rows = (['section','label','value']);
        push @rows, map { ['summary', $_->[0], $r->{summary}{$_->[0]}] } @metrics;
        push @rows, ['summary','duration_seconds',$r->{duration_seconds}];
        for my $section (sections($r)) {
            push @rows, map { [$section->[0], $_->{label}, $_->{count}] } @{$section->[2]};
        }
        return join('', map { join(',', map { csv_field($_) } @$_) . "\r\n" } @rows);
    }
    my $out = "LogScope 1.0\n\n";
    $out .= sprintf("%-22s %d\n", $_->[1], $r->{summary}{$_->[0]}) for @metrics;
    $out .= sprintf("%-22s %.3f s\n", 'Processing duration', $r->{duration_seconds});
    for my $section (sections($r)) {
        $out .= "\n$section->[1]\n";
        my @rows = @{$section->[2]};
        @rows = grep { $_->{count} } @rows if $section->[0] eq 'hours_utc';
        $out .= "  (none)\n" unless @rows;
        for my $row (@rows) {
            (my $label = $row->{label}) =~ s/[\x00-\x1f\x7f-\x9f]/?/g;
            $out .= sprintf("  %8d  %s\n", $row->{count}, $label);
        }
    }
    return $out;
}
1;
