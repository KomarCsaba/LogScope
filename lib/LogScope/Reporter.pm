package LogScope::Reporter;
use v5.20;
use warnings;
use Exporter 'import';
use JSON::PP;
our @EXPORT_OK = qw(render);

my @metrics = (
    [ lines         => 'Lines read' ],
    [ malformed     => 'Malformed lines' ],
    [ filtered      => 'Filtered lines' ],
    [ requests      => 'Total requests' ],
    [ unique_ips    => 'Unique IPs' ],
    [ bytes         => 'Transferred bytes' ],
    [ client_errors => 'Client errors (4xx)' ],
    [ server_errors => 'Server errors (5xx)' ],
);

sub sections {
    my ($report) = @_;
    my $settings = $report->{settings};
    return (
        [ 'urls',       'Top requested URLs', $report->{rankings}{urls} ],
        [ 'ips',        'Most active IPs',    $report->{rankings}{ips} ],
        [ 'error_urls', 'URLs returning 5xx', $report->{rankings}{error_urls} ],
        [
            'hours_utc',
            'Requests by hour (UTC)',
            [
                map { +{ label => sprintf( '%02d:00', $_ ), count => $report->{hours_utc}[$_] } }
                    0 .. 23
            ]
        ],
        [ 'volume', "IPs above $settings->{requests} requests", $report->{alerts}{volume} ],
        [
            'auth', "IPs with at least $settings->{auth} responses of 401/403",
            $report->{alerts}{auth}
        ],
        [
            'burst',
            "IPs with at least $settings->{burst} requests in $settings->{window}s (peak count)",
            $report->{alerts}{burst}
        ],
    );
}

sub csv_field {
    my ($value) = @_;
    # Egyes táblázatkezelők levágják a kezdő térközöket, vagy a teljes szélességű műveleti jeleket is képletkezdetként értelmezik.
    $value = "'$value" if $value =~ /\A(?:[\t\r\n]|[\p{Space}\p{Cf}]*[=+\@\x2d\x{ff1d}\x{ff0b}\x{ff0d}\x{ff20}])/;
    $value =~ s/"/""/g;
    return qq{"$value"};
}

sub render {
    my ( $report, $format ) = @_;
    return JSON::PP->new->canonical->pretty->encode($report) if $format eq 'json';
    return _render_csv($report)                              if $format eq 'csv';
    return _render_text($report);
}

sub _render_csv {
    my ($report) = @_;
    my @rows = ( [ 'section', 'label', 'value' ] );
    push @rows, map { [ 'summary', $_->[0], $report->{summary}{ $_->[0] } ] } @metrics;
    push @rows, [ 'summary', 'duration_seconds', $report->{duration_seconds} ];
    for my $section ( sections($report) ) {
        push @rows, map { [ $section->[0], $_->{label}, $_->{count} ] } @{ $section->[2] };
    }
    return join(
        '',
        map {
            join( ',', map { csv_field($_) } @$_ ) . "\r\n"
        } @rows
    );
}

sub _render_text {
    my ($report) = @_;
    my $out = "LogScope 1.0\n\n";
    $out .= sprintf( "%-22s %d\n",     $_->[1], $report->{summary}{ $_->[0] } ) for @metrics;
    $out .= sprintf( "%-22s %.3f s\n", 'Processing duration', $report->{duration_seconds} );
    for my $section ( sections($report) ) {
        $out .= "\n$section->[1]\n";
        my @rows = @{ $section->[2] };
        @rows = grep { $_->{count} } @rows if $section->[0] eq 'hours_utc';
        $out .= "  (none)\n" unless @rows;
        for my $row (@rows) {

            # A kérés célja a terminál működését befolyásoló vezérlőkaraktereket is tartalmazhat.
            ( my $label = $row->{label} ) =~ s/[\x00-\x1f\x7f-\x9f]/?/g;
            $out .= sprintf( "  %8d  %s\n", $row->{count}, $label );
        }
    }
    return $out;
}
1;
