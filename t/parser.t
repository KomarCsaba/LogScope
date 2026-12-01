use v5.20;
use warnings;
use Test2::V0;
use LogScope::Parser qw(parse_line valid_date);

my $line =
'2001:db8:0:0::1 - jane [01/Dec/2026:00:15:12 +0130] "GET /items?q=1 HTTP/2.0" 304 - "-" "Agent \"quoted\""';
my $record = parse_line("$line\r\n");
is $record->{date},  '2026-11-30',       'positive offset crosses midnight';
is $record->{hour},  22,                 'UTC hour';
is $record->{ip},    '2001:db8::1',      'canonical IPv6';
is $record->{url},   '/items?q=1',       'keeps query string';
is $record->{bytes}, 0,                  'absent byte count';
is $record->{agent}, 'Agent \"quoted\"', 'quoted log escapes preserved';
my $west = $line =~ s/\+0130/-0130/r;
is parse_line($west)->{hour}, 1, 'negative offset';

for my $case (
    [ '01/Dec',          '31/Nov' ],
    [ '+0130',           '+0160' ],
    [ 'HTTP/2.0',        'oops' ],
    [ '304',             '700' ],
    [ '2001:db8:0:0::1', '999.0.0.1' ]
    )
{
    my $bad = $line =~ s/\Q$case->[0]\E/$case->[1]/r;
    ok !parse_line($bad), "reject $case->[1]";
}
ok !parse_line(''),                       'empty line';
ok !parse_line( substr( $line, 0, -1 ) ), 'unterminated quoted field';
ok valid_date('2024-02-29'),              'leap date';
ok !valid_date('2025-02-29'),             'invalid leap date';
done_testing;
