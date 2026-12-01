package LogScope::Analyzer;
use v5.20;
use warnings;
use DBI;
use File::Spec;
use File::Temp         ();
use LogScope::Parser   qw(parse_line);
use LogScope::Security qw(activity_report);

sub new {
    my ( $class, %options ) = @_;
    my $dir  = File::Temp->newdir;
    my $path = File::Spec->catfile( "$dir", 'traffic.sqlite' );
    my $db   = DBI->connect(
        "dbi:SQLite:dbname=$path",
        '', '',
        {
            RaiseError     => 1,
            PrintError     => 0,
            AutoCommit     => 1,
            sqlite_unicode => 1,
        }
    );

    # Hosszú futásnál az IP-címek, URL-ek és időablakonkénti adatok már nem feltétlenül férnek el a memóriában.
    $db->do('PRAGMA temp_store = FILE');
    $db->do('PRAGMA cache_size = -8192');
    $db->do(
        'CREATE TABLE clients(ip TEXT PRIMARY KEY, requests INTEGER, denied INTEGER) WITHOUT ROWID'
    );
    $db->do(
        'CREATE TABLE urls(url TEXT PRIMARY KEY, requests INTEGER, errors INTEGER) WITHOUT ROWID');
    $db->do(
'CREATE TABLE seconds(ip TEXT, stamp INTEGER, n INTEGER, PRIMARY KEY(ip,stamp)) WITHOUT ROWID'
    );
    my %updates = (
        clients => $db->prepare(
            q{
            INSERT INTO clients VALUES(?,1,?)
            ON CONFLICT(ip) DO UPDATE SET
                requests=requests+1, denied=denied+excluded.denied
        }
        ),
        urls => $db->prepare(
            q{
            INSERT INTO urls VALUES(?,1,?)
            ON CONFLICT(url) DO UPDATE SET
                requests=requests+1, errors=errors+excluded.errors
        }
        ),
        seconds => $db->prepare(
            q{
            INSERT INTO seconds VALUES(?,?,1)
            ON CONFLICT(ip,stamp) DO UPDATE SET
                n=n+1
        }
        ),
    );
    $db->begin_work;
    return bless {
        dir     => $dir,
        db      => $db,
        updates => \%updates,
        options => { top => 10, requests => 1000, auth => 5, burst => 100, window => 60, %options },
        totals  => {
            map { $_ => 0 } qw(lines malformed filtered requests bytes client_errors server_errors)
        },
        hours => [ (0) x 24 ],
    }, $class;
}

sub ingest {
    my ( $self,   $line ) = @_;
    my ( $totals, $opts ) = @$self{qw(totals options)};
    ++$totals->{lines};
    my $request = parse_line($line);
    unless ($request) { ++$totals->{malformed}; return }
    if (   ( defined $opts->{from} && $request->{date} lt $opts->{from} )
        || ( defined $opts->{to}     && $request->{date} gt $opts->{to} )
        || ( defined $opts->{method} && $request->{method} ne $opts->{method} ) )
    {
        ++$totals->{filtered};
        return;
    }
    my $status = $request->{status};
    ++$totals->{requests};
    $totals->{bytes} += $request->{bytes};
    ++$totals->{client_errors} if $status >= 400 && $status < 500;
    ++$totals->{server_errors} if $status >= 500;
    ++$self->{hours}[ $request->{hour} ];
    my $updates = $self->{updates};
    $updates->{clients}->execute( $request->{ip}, ( $status == 401 || $status == 403 ) ? 1 : 0 );
    $updates->{urls}->execute( $request->{url}, $status >= 500                         ? 1 : 0 );
    $updates->{seconds}->execute( @$request{qw(ip epoch)} );

    # A kötegelt írás korlátozza a tranzakciók méretét, így nem kell minden kérés után commitot végezni.
    if ( $totals->{requests} % 10000 == 0 ) {
        $self->{db}->commit;
        $self->{db}->begin_work;
    }
}

sub report {
    my ($self) = @_;
    my ( $db, $opts ) = @$self{qw(db options)};
    my %rank;
    for my $group (
        [ urls       => 'urls',    'url', 'requests' ],
        [ ips        => 'clients', 'ip',  'requests' ],
        [ error_urls => 'urls',    'url', 'errors' ]
        )
    {
        my ( $key, $table, $label, $count ) = @$group;
        $rank{$key} = $db->selectall_arrayref(
            qq{
            SELECT $label AS label, $count AS count FROM $table
            WHERE $count > 0 ORDER BY count DESC, label LIMIT ?
        }, { Slice => {} }, $opts->{top}
        );
    }
    my ($unique) = $db->selectrow_array('SELECT COUNT(*) FROM clients');
    return {
        summary   => { %{ $self->{totals} }, unique_ips => $unique },
        rankings  => \%rank,
        hours_utc => [ @{ $self->{hours} } ],
        alerts    => activity_report( $db, $opts ),
        settings  => {%$opts}
    };
}

sub DESTROY {
    my ($self) = @_;
    delete $self->{updates};
    my $db = delete $self->{db} or return;
    $db->rollback unless $db->{AutoCommit};
    $db->disconnect;
}
1;
