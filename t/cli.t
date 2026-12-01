use v5.20;
use warnings;
use Test2::V0;
use JSON::PP   qw(decode_json);
use File::Temp qw(tempdir);
use File::Spec;

sub cli {
    open my $pipe, '-|', $^X, 'bin/logscope', @_ or die $!;
    local $/;
    my $text = <$pipe> // '';
    close $pipe;
    return ( $? >> 8, $text );
}
my @input = ( '--input', 'sample_data/access.log' );
my ( $exit_code, $json ) = cli( @input, '--format', 'json' );
is $exit_code,                              0, 'success';
is decode_json($json)->{summary}{requests}, 8, 'sample analysed';
my ( undef, $csv ) = cli( @input, '--format', 'csv' );
like $csv, qr/"summary","malformed","1"/, 'CSV counts malformed records';
my ( undef, $text ) = cli( @input, '--auth-threshold', 3 );
like $text, qr/at least 3 responses of 401\/403\n\s+3\s+198\.51\.100\.8/,
    'readable activity report';
my $path = File::Spec->catfile( tempdir( CLEANUP => 1 ), 'report.json' );
is [ cli( @input, '--format', 'json', '--output', $path ) ], [ 0, '' ], 'file export';
ok -s $path, 'report written';
ok( ( cli( @input, '--output', $path ) )[0] != 0,        'existing file protected' );
ok( ( cli( @input, '--from',   '2026-02-30' ) )[0] != 0, 'invalid date fails' );
my ( undef, $twice ) = cli( @input, 'sample_data/access.log', '--format', 'json' );
is decode_json($twice)->{summary}{requests}, 16, 'multiple inputs';
done_testing;
