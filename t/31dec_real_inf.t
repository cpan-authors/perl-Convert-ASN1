#!/usr/bin/perl
# Decoding PLUS-INFINITY / MINUS-INFINITY (X.690 8.5.9) must work as the first
# REAL operation in a process. It used to die with "Undefined subroutine
# &POSIX::HUGE_VAL" unless a binary REAL had been decoded, or any REAL
# encoded, beforehand. Nothing here may load POSIX or touch another REAL
# before test 4.

use strict;
use warnings;
use lib 'lib';
use Convert::ASN1;
BEGIN { require './t/funcs.pl' }

print "1..8\n";

my ($asn, $ret);
my $inf = 9**9**9;

btest 1, $asn = Convert::ASN1->new;
btest 2, $asn->prepare('r REAL') or warn $asn->error;

# only meaningful while POSIX is still unloaded; a harness that preloads it
# (Devel::Cover, for one) cannot show the bug
print "# POSIX already loaded, tests 4-5 prove nothing here\n" if $INC{'POSIX.pm'};
btest 3, 1;

btest 4, $ret = $asn->decode("\x09\x01\x40") or warn $asn->error;
ntest 5, $inf, $ret ? $ret->{r} : 'undef';

btest 6, $ret = $asn->decode("\x09\x01\x41") or warn $asn->error;
ntest 7, -$inf, $ret ? $ret->{r} : 'undef';

# and from a second, untouched object
my $fresh = Convert::ASN1->new;
$fresh->prepare('r REAL') or warn $fresh->error;
btest 8, ($ret = $fresh->decode("\x09\x01\x41")) && $ret->{r} == -$inf;
