package LogScope::Parser;
use v5.20;
use warnings;
use Exporter 'import';
use Socket      qw(AF_INET AF_INET6 inet_pton inet_ntop);
use Time::Local qw(timegm);
our @EXPORT_OK = qw(parse_line valid_date);

my %month;
@month{qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)} = 0 .. 11;

# A fordított perjel és az utána álló karakter egy egység. Így a mezőn belüli védett idézőjel sem zárja le a mezőt.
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

    # A timegm UTC-ként értelmezi a helyi időt, ezért a naplózott időeltolás levonásával kapjuk meg a kérés tényleges időpontját.
    $epoch -= ( $sign eq '+' ? 1 : -1 ) * ( $oh * 3600 + $om * 60 );
    return $epoch;
}

# Érvényes sorból egységes kérésrekordot készít, hibás sornál undef értéket ad vissza.
sub parse_line {
    my ($line) = @_;
    my ( $ip, $timestamp, $request, $status, $bytes, $referer, $agent ) = $line =~ m{
            \A(\S+) [ ] \S+ [ ] \S+ [ ]       # kliens címe, ident-azonosító, hitelesített felhasználó
            \[([^\]]+)\] [ ] "($quoted)" [ ]  # időbélyeg és HTTP-kéréssor
            ([1-5]\d\d) [ ] (-|\d+) [ ]       # HTTP-állapotkód és a válasz mérete bájtban
            "($quoted)" [ ] "($quoted)"       # hivatkozó oldal és a kliens User-Agent mezője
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
