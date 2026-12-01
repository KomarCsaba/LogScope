# LogScope

[Magyar dokumentáció](README.md)

LogScope is a Perl command-line tool for investigating Apache and Nginx access logs in Combined Log Format. It ranks request targets and clients, counts errors and response bytes, and finds IPs with sustained volume, repeated access denials, or short bursts of activity. Each alert reports an observed count for investigation.

## Try the sample

Use Perl 5.20 or newer with `cpanm` available. From the project root, install the dependencies and run the demo. On Windows, Strawberry Perl provides a native Perl environment.

```sh
cpanm --installdeps --with-develop .
perl bin/logscope --input sample_data/access.log --auth-threshold 3 --burst-threshold 3 --window 10
prove -lr t
```

The sample contains nine lines. Eight requests from three IPs transfer 3,148 bytes. One malformed line is skipped. Two requests to `/checkout` return 5xx responses. The demo flags `198.51.100.8` for three denied login requests within six seconds. The auth and burst rules both match those same requests.

## Usage

```sh
# Rank endpoints across rotated files. Quoted wildcards work on Windows too.
perl bin/logscope --input "logs/*.log" --top 20 --progress

# Count POST requests during one UTC day and write a new JSON file
perl bin/logscope --input sample_data/access.log --from 2026-12-01 --to 2026-12-01 --method POST --format json --output traffic.json

# Export a CSV with section, label, and value columns
perl bin/logscope --input sample_data/access.log --format csv --output traffic.csv

# Read a pipeline on systems with gzip
gzip -dc access.log.1.gz | perl bin/logscope --input - --top 5

# Read the existing file, then display changed cumulative snapshots until Ctrl+C
perl bin/logscope --input /var/log/nginx/access.log --follow --interval 5
```

Run `perl bin/logscope --help` for all options. Terminal output shows hours with traffic. JSON and CSV include all 24 UTC hour-of-day buckets. Progress messages go to stderr so stdout can be piped into other tools. Report files are created exclusively to protect existing files.

### How to interpret a report

CSV export prefixes formula-like cells with an apostrophe before applying CSV quoting. For example, a logged target of `=1+1` appears as `'=1+1` in the CSV data. Use JSON when you need the exact original target for further analysis.

| Measurement | Definition |
| --- | --- |
| Request count | Parsed lines that pass the inclusive UTC date range and case-sensitive method filter. Lines read = requests + filtered + malformed. |
| Request target | Includes the query string as logged. Different query strings rank separately. |
| Response bytes | Logged response size. A dash contributes zero bytes. |
| Error counts | 400–499 are client errors and 500–599 are server errors. The error URL ranking counts only server errors. |
| Request volume | More than `--request-threshold` matched requests from an IP across all inputs. Default 1,000. |
| Repeated denial | At least `--auth-threshold` combined 401 and 403 responses from an IP. Default 5. |
| Burst | At least `--burst-threshold` requests within any `--window` consecutive seconds for one IP. Defaults are 100 requests in 60 seconds. Each IP appears once with its highest count. |

Rankings show up to `--top` rows per section. Equal counts are ordered by label. The parser accepts numeric IPv4 and IPv6 clients, normalises equivalent IPv6 spellings, and handles escaped characters in quoted fields. It expects a method, request target and HTTP version. Placeholders for an entire request, custom log formats, and invalid dates count as malformed. Input text is decoded as UTF-8 with replacement for invalid bytes. Standard Combined Format contains no latency measurement.

## Implementation

To follow one request through the code, start with the first `/login` entry in the sample. `parse_line` converts its `01:00:00 +0100` timestamp to midnight UTC. `ingest` counts the 401 response for both the client and the URL. When `report` runs, `activity_report` groups that entry with the next two login attempts. `render` displays the resulting counts.

- `bin/logscope` validates arguments, streams input, applies output options, and coordinates the modules.
- `Parser.pm` validates each entry and uses its numeric time-zone offset to compute the request instant.
- `Analyzer.pm` keeps fixed-size summary and hourly counters in Perl. Prepared SQLite statements maintain per-IP, per-target, and per-IP-per-second counts in a temporary directory.
- `Security.pm` calculates exact rolling counts over sorted second buckets. An event precisely 60 seconds before the end of a 60-second window is excluded. File order does not affect the result.
- `Reporter.pm` renders the same report as text, JSON, or CSV.
- `Follower.pm` polls a regular file, buffers unfinished lines, drains the old file on rename-based rotation, and checks previously read bytes to detect truncation.

Temporary disk usage grows with distinct clients, targets, and occupied IP-second buckets. Exact bursts require retaining those buckets for the run, including in follow mode. Memory use also depends on the longest input line and requested result size. Each follow snapshot reruns the rankings over the accumulated data. Unix-style rename rotation uses device and inode identity. Polling can miss writes made after an old file has been drained, or a truncate-and-rewrite that reproduces the same trailing bytes.

## Tests

The scale test streams 120,000 generated entries through the analyser, checks exact totals for 4,096 clients, and takes six cumulative reports. Additional regression cases cover 256 KiB fields, UTF-8 output, CSV formula prefixes, fractional-hour offsets, and successive follow snapshots.

`prove -lr t` runs the Test2::V0 suite. It covers parsing, UTC date boundaries, malformed records, filtering, stable rankings, overlapping burst windows, threshold equality, partial writes, truncation, Unix rotation, and CLI exports. The GitHub Actions workflow runs the same command on Ubuntu for pushes and pull requests.

## Follow-mode performance baseline

Run `perl bench/follow-baseline.pl` to reproduce the workload. An optional positive argument sets the entry count. The script generates a temporary Combined Format file with 100 requests per logged second, 4,096 rotating clients, and 1,000 request targets. It streams that file through the analyser and renders a cumulative text report every 20,000 entries and at EOF.

One Windows run using Strawberry Perl 5.42.3 and SQLite 3.51.1 processed **120,000 requests in 6.799 seconds**. The Perl process peaked at **33,976,320 bytes (32.40 MiB)** of resident memory. The final main SQLite file occupied **2,899,968 bytes (2.77 MiB)**.

| Cumulative requests | Report calculation and rendering | Main SQLite file |
| ---: | ---: | ---: |
| 20,000 | 42 ms | 589,824 bytes |
| 40,000 | 78 ms | 1,036,288 bytes |
| 60,000 | 96 ms | 1,531,904 bytes |
| 80,000 | 143 ms | 1,966,080 bytes |
| 100,000 | 179 ms | 2,445,312 bytes |
| 120,000 | 190 ms | 2,899,968 bytes |

Elapsed time covers analyser startup, file reads, parsing, aggregation, and the six reports. Fixture generation, follow polling, and terminal writes are outside the timer. Memory is the OS-reported process lifetime high-water mark, including fixture generation. The script reads peak working set on Windows and `VmHWM` on Linux, and emits JSON null where unavailable. Database sizes are physical main-file lengths at each checkpoint and exclude journals and SQLite scratch files. The increasing snapshot cost is the baseline for evaluating retention or incremental burst calculations. The test checks counts without enforcing machine-specific timing thresholds.

## License

[MIT](LICENSE)

