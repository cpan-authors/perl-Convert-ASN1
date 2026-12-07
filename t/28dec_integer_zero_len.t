#!/usr/bin/perl
# A zero-length INTEGER is invalid BER (X.690 8.3.1: at least one content octet).
# It used to be decoded as 0 with an "uninitialized value" warning.

use strict;
use warnings;
use lib 'lib';
use Convert::ASN1;
BEGIN { require './t/funcs.pl' }

print "1..6\n";

my @warnings;
local $SIG{__WARN__} = sub { push @warnings, @_ };

my ($asn, $ret);
btest 1, $asn = Convert::ASN1->new;
btest 2, $asn->prepare('i INTEGER') or warn $asn->error;

# zero-length INTEGER is rejected, without a Perl warning
$ret = $asn->decode("\x02\x00");
btest 3, !defined($ret);
btest 4, !@warnings;

# valid INTEGERs still decode
btest 5, ($ret = $asn->decode("\x02\x01\x05")) && $ret->{i} == 5;
btest 6, ($ret = $asn->decode("\x02\x02\xff\x7f")) && $ret->{i} == -129;
