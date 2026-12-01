package LogScope::Parser;
use v5.20;
use warnings;
use Exporter 'import';
use Socket      qw(AF_INET AF_INET6 inet_pton inet_ntop);
use Time::Local qw(timegm);
our @EXPORT_OK = qw(parse_line valid_date);

my %month;
@month{qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)} = 0 .. 11;

# A backslash consumes the following character, including a quote inside a field.
my $quoted = qr/(?:[^"\\\r\n]++|\\[^\r\n])*/;

sub valid_date {
    my ($date) = @_;
    my ( $y, $m, $d ) = $date =~ /\A([1-9]\d{3})-(\d\d)-(\d\d)\z/ or return;
    return defined eval { timegm( 0, 0, 0, $d, $m - 1, $y ) };
}

sub _utc_epoch {
    my ($timestamp) = @_;
    my ( $day, $mon, $year, $hour, $min, $sec, $sign, $oh, $om ) =
        $timestamp =~
        m{\A(\d\d)/([A-Z][a-z]{2})/([1-9]\d{3}):(\d\d):(\d\d):(\d\d) ([+-])(\d\d)(\d\d)\z}
        or return;
    return unless exists $month{$mon} && $oh < 24 && $om < 60;
    my $epoch = eval { timegm( $sec, $min, $hour, $day, $month{$mon}, $year ) };
    return unless defined $epoch;

    # timegm interprets the wall clock as UTC. Subtract the logged offset to recover the instant.
    $epoch -= ( $sign eq '+' ? 1 : -1 ) * ( $oh * 3600 + $om * 60 );
    return $epoch;
}

# Return a normalised request record, or undef for a malformed log entry.
sub parse_line {
    my ($line) = @_;
    my ( $ip, $timestamp, $request, $status, $bytes, $referer, $agent ) = $line =~ m{
            \A(\S+) [ ] \S+ [ ] \S+ [ ]       # client, ident, authenticated user
            \[([^\]]+)\] [ ] "($quoted)" [ ]  # timestamp and request line
            ([1-5]\d\d) [ ] (-|\d+) [ ]       # HTTP status and response bytes
            "($quoted)" [ ] "($quoted)"       # referer and user agent
            \r?\n?\z
        }x or return;
    my ( $method, $url ) =
        $request =~ m{\A([A-Za-z0-9!#\$%&'*+.^_\x60|~-]+) (\S+) HTTP/\d+(?:\.\d+)?\z}
        or return;
    my $epoch = _utc_epoch($timestamp);
    return unless defined $epoch;

    my $family = index( $ip, ':' ) >= 0 ? AF_INET6 : AF_INET;
    my $packed = inet_pton( $family, $ip ) or return;
    my @utc    = gmtime $epoch;
    return {
        ip      => inet_ntop( $family, $packed ),
        epoch   => $epoch,
        date    => sprintf( '%04d-%02d-%02d', $utc[5] + 1900, $utc[4] + 1, $utc[3] ),
        hour    => $utc[2],
        method  => $method,
        url     => $url,
        status  => 0 + $status,
        bytes   => $bytes eq '-' ? 0 : 0 + $bytes,
        referer => $referer,
        agent   => $agent,
    };
}
1;
