requires 'perl', '5.020';
requires 'DBI';
requires 'DBD::SQLite', '1.64';
on 'test' => sub {
    requires 'Test2::V0';
};
