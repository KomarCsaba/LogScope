use v5.20;
use warnings;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Spec;
use LogScope::Follower qw(follow_file);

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

# Each snapshot triggers the next writer action, so the test needs no timing guesses.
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
done_testing;
