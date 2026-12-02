#!/usr/bin/perl
# Replace every email address in a mysqldump stream with a fake, unique one:
#   jane.doe@gmail.com  ->  user-1f3870be274f@example.invalid
# The same address always maps to the same fake (case-insensitive), so unique indexes
# still hold and orders/customers/reservations still match up by email.
# PHP-serialized strings (s:N:"...") get their length prefix fixed so they still unserialize.
#
#   ssh prod 'mysqldump ... DBNAME' | perl v3/scrub-emails.pl | gzip > v3/backups/ti-prod.sql.gz
use strict;
use warnings;
use Digest::MD5 qw(md5_hex);

# Skips retina image names like logo@2x.png, and addresses that are already fake.
my $email = qr/[A-Za-z0-9._%+-]+@(?!\d+x\.)(?!example\.invalid\b)(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}/;

sub fake { 'user-' . substr(md5_hex(lc shift), 0, 12) . '@example.invalid' }

sub scrub { my $s = shift; $s =~ s/($email)/fake($1)/ge; $s }

while (my $line = <>) {
    if (index($line, '@') < 0) { print $line; next; }
    # Serialized strings: the dump escapes quotes as \", and escapes never occur inside
    # an email, so the new length is just the old one plus the change in text length.
    $line =~ s{s:(\d+):\\"((?:(?!\\";).)*?)\\";}{
        my ($n, $old) = ($1, $2);
        my $new = scrub($old);
        's:' . ($n + length($new) - length($old)) . ':\\"' . $new . '\\";'
    }ge;
    print scrub($line);
}
