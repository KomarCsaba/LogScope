package LogScope::Follower;
use v5.20;
use warnings;
use Fcntl       qw(SEEK_SET);
use Time::HiRes qw(sleep time);
use Exporter 'import';
our @EXPORT_OK = qw(follow_file);

sub follow_file {
    my ( $path, $on_line, $snapshot, $stop, $interval ) = @_;
    open my $fh, '<:raw', $path or die "Cannot open $path: $!\n";
    my ( $partial, $tail, $offset, $report_changed ) = ( '', '', 0, 1 );
    my $next_snapshot_at = time + $interval;
    while ( !$$stop ) {
        if ($offset) {

            # Check before reading: a truncated file may already have grown past pos.
            sysseek( $fh, $offset - length($tail), SEEK_SET ) // die "Cannot seek $path: $!";
            my $check = sysread( $fh, my $anchor, length($tail) );
            die "Cannot read $path: $!" unless defined $check;
            if ( $anchor ne $tail ) {
                sysseek( $fh, 0, SEEK_SET ) // die "Cannot rewind $path: $!";
                ( $partial, $tail, $offset ) = ( '', '', 0 );
            }
        }
        my $bytes_read = sysread( $fh, my $chunk, 65536 );
        die "Cannot read $path: $!\n" unless defined $bytes_read;
        if ($bytes_read) {
            $offset += $bytes_read;
            $tail = substr( $tail . $chunk, -64 );
            $partial .= $chunk;

            # Deliver complete lines now. Keep the final fragment for the next read.
            my $start = 0;
            while ( ( my $end = index( $partial, "\n", $start ) ) >= 0 ) {
                $on_line->( substr( $partial, $start, $end + 1 - $start ) );
                $start          = $end + 1;
                $report_changed = 1;
            }
            substr( $partial, 0, $start, '' );
        }
        else {
            my @open = stat($fh);
            my @live = stat($path);
            if ( @live && ( $open[0] != $live[0] || $open[1] != $live[1] ) ) {

                # Drain the old descriptor to EOF before switching to the new inode.
                open my $replacement, '<:raw', $path or next;
                $fh = $replacement;
                ( $partial, $tail, $offset ) = ( '', '', 0 );
            }
            sleep 0.2;
        }
        if ( $report_changed && time >= $next_snapshot_at ) {
            $snapshot->();
            $report_changed   = 0;
            $next_snapshot_at = time + $interval;
        }
    }
    $snapshot->() if $report_changed;
}
1;
