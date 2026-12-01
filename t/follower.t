use v5.20;
use warnings;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Spec;
use LogScope::Follower qw(follow_file);
use LogScope::Analyzer;

my $path = File::Spec->catfile( tempdir( CLEANUP => 1 ), 'access.log' );

sub write_bytes {
    my ( $mode, $bytes ) = @_;
    open my $handle, $mode, $path or die $!;
    print {$handle} $bytes;
    close $handle or die $!;
}
write_bytes( '>:raw', "first\npart" );
my ( $stop, @lines );
local $SIG{ALRM} = sub { die 'follower timeout' };
alarm 10;

# Minden jelentés után a teszt indítja a következő írást, így a lépések sorrendje nem függ a futás sebességétől.
follow_file(
    $path,
    sub { push @lines, $_[0] },
    sub {
        if    ( @lines == 1 ) { write_bytes( '>>:raw', "ial\n" ) }
        elsif ( @lines == 2 ) { write_bytes( '>:raw',  "new\n" ) }
        elsif ( @lines == 3 && $^O ne 'MSWin32' ) {
            rename( $path, "$path.1" ) or die $!;
            write_bytes( '>:raw', "rotated\n" );
        }
        else { $stop = 1 }
    },
    \$stop,
    0
);
alarm 0;
my @expected = ( "first\n", "partial\n", "new\n" );
push @expected, "rotated\n" unless $^O eq 'MSWin32';
is \@lines, \@expected, 'follow completes partial lines and detects file changes';

my $entry = qq{192.0.2.1 - - [01/Dec/2026:00:00:00 +0000] "GET / HTTP/1.1" 403 1 "-" "-"\n};
write_bytes('>:raw', $entry);
my $analyzer = LogScope::Analyzer->new(auth => 1);
my @snapshots;
$stop = 0;
alarm 10;
follow_file($path, sub { $analyzer->ingest($_[0]) }, sub {
    my $report = $analyzer->report;
    push @snapshots, [$report->{summary}{requests}, $report->{alerts}{auth}[0]{count}];
    if (@snapshots == 5) { $stop = 1 }
    else { write_bytes('>>:raw', $entry) }
}, \$stop, 0);
alarm 0;
is \@snapshots, [map { [$_, $_] } 1..5], 'five follow snapshots count each appended line once';
done_testing;
