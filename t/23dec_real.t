#!/usr/bin/perl
# Tests for _dec_real: exponent bounds (F4) and base/scale handling (issue #88).

use strict;
use warnings;
use lib 'lib';
use Convert::ASN1;
BEGIN { require './t/funcs.pl' }

print "1..49\n";

my ($asn, $ret);

btest 1, $asn = Convert::ASN1->new;
btest 2, $asn->prepare('r REAL') or warn $asn->error;

# Helper: build a BER REAL from raw content bytes.
sub make_real { "\x09" . chr(length $_[0]) . $_[0] }

# --- 3: zero-length REAL decodes to 0.0 ---
btest 3, $ret = $asn->decode(make_real('')) or warn $asn->error;
btest 4, $ret->{r} == 0.0;

# --- 5: valid binary REAL (1.0 base-2: first=0x80, exp=0, mant=1) ---
# 09 03 80 00 01  -> binary, exp=0, mant=1 -> 1.0
my $one = make_real("\x80\x00\x01");
btest 5, $ret = $asn->decode($one) or warn $asn->error;
btest 6, $ret->{r} == 1.0;

# --- 7: expLen > content length is rejected (buffer overread / quadratic) ---
# 09 01 80  -> binary, expLen=1, but content is only 1 byte (the first byte) -> invalid
my $overread = make_real("\x80");
btest 7, !defined($asn->decode($overread));
btest 8, ($asn->error || '') =~ /REAL decode error/;

# --- 9: long-form exponent off-by-one fix: valid encoding gives correct value ---
# Binary REAL, long-form exponent (bits 0-1 = 11 = 3 -> long form):
# first = 0x83 (binary, base-2, long-exp), expLen-byte = 0x01, exp = 0x00, mant = 0x01
# -> 1.0
my $longexp = make_real("\x83\x01\x00\x01");
btest 9, $ret = $asn->decode($longexp) or warn $asn->error;
btest 10, $ret->{r} == 1.0;

# --- 11-12: a 4-byte long-form exponent still decodes ---
# first = 0x83, expLen-byte = 0x04, exp = 0, mant = 0x01 -> 1.0
btest 11, $ret = $asn->decode(make_real("\x83\x04\x00\x00\x00\x00\x01")) or warn $asn->error;
btest 12, $ret && $ret->{r} == 1.0;

# --- 13-15: an exponent longer than 4 bytes is rejected rather than
# decoded as a bigint, which once led to computing an enormous exact power ---
my $t = time;
local $SIG{ALRM} = sub { die "timeout\n" };
eval { alarm 10 };    # fail rather than hang if the check is lost
btest 13, !defined($asn->decode(make_real("\x83\x05\x01\x01\x01\x01\x01\xff")));
eval { alarm 0 };
btest 14, ($asn->error || '') =~ /REAL decode error/;
btest 15, time - $t < 2;

# --- 16-17: a long-form exponent length octet of 0 is invalid and must be
# reported as a REAL error, not as an INTEGER error from _dec_integer ---
# first = 0x83, expLen-byte = 0x00, mant = 0x01
btest 16, !defined($asn->decode(make_real("\x83\x00\x01")));
btest 17, ($asn->error || '') =~ /^REAL decode error/;

# --- 18-29: base 8 and base 16 (X.690 8.5.7.2); value = M * 2**F * B**E ---
# The mantissa normalisation must not be scaled by the base (issue #88).
my @base = (
  # content octets              expected
  [ "\x90\x00\x01",             1      ],   # base 8,  E=0,  M=1
  [ "\xa0\x00\x01",             1      ],   # base 16, E=0,  M=1
  [ "\x90\x01\x01",             8      ],   # base 8,  E=1,  M=1
  [ "\xa0\xff\x01",             0.0625 ],   # base 16, E=-1, M=1
  [ "\x90\x00\x01\x00",         256    ],   # base 8,  E=0,  M=0x0100
  [ "\xe0\x01\x03",             -48    ],   # base 16, E=1,  M=3, negative
);
my $test = 18;
for my $t (@base) {
  btest $test++, $ret = $asn->decode(make_real($t->[0])) or warn $asn->error;
  ntest $test++, $t->[1], $ret ? $ret->{r} : 'undef';
}

# --- 30-33: scale factor F (bits 3-2) is a power of two whatever the base ---
btest 30, $ret = $asn->decode(make_real("\x84\x00\x01")) or warn $asn->error;
ntest 31, 2, $ret->{r};                     # base 2, F=1
btest 32, $ret = $asn->decode(make_real("\x9c\x00\x01")) or warn $asn->error;
ntest 33, 8, $ret->{r};                     # base 8, F=3

# --- 34-35: base bits 11 are reserved and must be rejected ---
# error() keeps the message from an earlier failure, so use a fresh object
my $fresh = Convert::ASN1->new;
$fresh->prepare('r REAL') or warn $fresh->error;
btest 34, !defined($fresh->decode(make_real("\xb0\x00\x01")));
btest 35, ($fresh->error || '') =~ /^REAL decode error/;

# --- 36-37: a mantissa too long for a double on its own still decodes when
# the exponent brings the value back into range: 2**1592 * 2**-1592 ---
my $long = "\x81" . pack("n", -1592 & 0xffff) . "\x01" . ("\x00" x 199);
btest 36, $ret = $asn->decode("\x09\x81" . chr(length $long) . $long) or warn $asn->error;
ntest 37, 1, $ret ? $ret->{r} : 'undef';

# --- 38-39: leading zero octets in the mantissa do not change the value,
# however many there are ---
$long = "\x80\x00" . ("\x00" x 200) . "\x01";
btest 38, $ret = $asn->decode("\x09\x81" . chr(length $long) . $long) or warn $asn->error;
ntest 39, 1, $ret ? $ret->{r} : 'undef';

# --- 40-49: extreme 4-byte exponents saturate to Inf or 0; they must not wrap
# when scaled by the base and passed to ldexp as a C int ---
my $inf = 9**9**9;
my @extreme = (
  [ "\x83\x04\x7f\xff\xff\xff\x01", $inf  ],   # base 2,  largest E
  [ "\xa3\x04\x7f\xff\xff\xff\x01", $inf  ],   # base 16, largest E
  [ "\xe3\x04\x7f\xff\xff\xff\x01", -$inf ],   # base 16, largest E, negative
  [ "\xa3\x04\x80\x00\x00\x00\xff", 0     ],   # base 16, smallest E
  [ "\xa3\x04\x7f\xff\xff\xff\x00", 0     ],   # zero mantissa, largest E
);
$test = 40;
for my $t (@extreme) {
  btest $test++, $ret = $asn->decode(make_real($t->[0])) or warn $asn->error;
  ntest $test++, $t->[1], $ret ? $ret->{r} : 'undef';
}
