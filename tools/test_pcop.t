#!/usr/bin/env perl
# Tests for core/onefit-3.1/perl/pcop (pcop 2): every command line of the
# original pcop (installed as pcop-orig) gives its output byte for byte, and
# the additions (several files, saved fits, --set, --diff, --safe, --err,
# --data, -p by plot-go) work and refuse what they must.
# Run: perl tools/test_pcop.t   (make pcop-selftest)
use strict;
use warnings;
use Test::More;
use File::Temp qw(tempdir);
use File::Basename qw(dirname);
use Cwd qw(abs_path);
use JSON::PP ();

my $HERE  = dirname(abs_path($0));
my $PERL  = "$HERE/../core/onefit-3.1/perl";
my $ORIG  = "$PERL/pcop-orig";   # the original, 2003
my $NEW   = "$PERL/pcop";        # pcop 2
my $dir   = tempdir('pcop-test-XXXXXX', TMPDIR => 1, CLEANUP => 1);
chdir $dir or die "$dir: $!";

sub spew  { open my $f, '>:raw', $_[0] or die "$_[0]: $!"; print {$f} $_[1]; close $f }
sub slurp { open my $f, '<:raw', $_[0] or return ''; local $/; scalar(<$f>) // '' }

# run(\@argv [, stdin file]): stdout, stderr, exit status of perl argv
sub run {
    my ($argv, $stdin) = @_;
    my $pid = fork() // die "fork: $!";
    if (!$pid) {
        open STDOUT, '>', "$dir/.out" or die;
        open STDERR, '>', "$dir/.err" or die;
        if (defined $stdin) { open STDIN, '<', $stdin or die } else { open STDIN, '<', '/dev/null' or die }
        exec $^X, @$argv or exit 127;
    }
    waitpid $pid, 0;
    return (slurp("$dir/.out"), slurp("$dir/.err"), $? >> 8);
}
sub orig  { run([$ORIG,  @{ $_[0] }], $_[1]) }
sub pcop  { run([$NEW, @{ $_[0] }], $_[1]) }

# ----------------------------------------------- pcop compatibility ---

spew('in.dat', "# header comment\n\@ grace line\n1 2 3\n2 4 9\ntext line\n\n  3 6 27 # tail\n"
    . "# mid comment\n4\t8 64\n5 10 125 | x\n6 12 216\n");

my @compat = (
    ['in.dat', '.', 'c1', 'c2'],
    ['in.dat', '.', 'c2', 'c1', 'c1*c2', 'lnb'],
    ['-b', 3, 'in.dat', '.', 'c1', 'sin(c2)'],
    ['-b', 4, '-nt', 'in.dat', '.', 'c1', 'c3'],
    ['-e', 5, 'in.dat', '.', 'c1', 'c3'],
    ['-e', 5, '-nb', 'in.dat', '.', 'c1', 'c3'],
    ['-b', 4, '-e', 8, '-ntb', 'in.dat', '.', 'c1', 'c3'],
    ['--clean', 'in.dat', '.', 'c1', 'c3'],
    ['--clean', '--comment=@', 'in.dat', '.', 'c1', 'c3'],
    ['--comment=@', 'in.dat', '.', 'c1', 'c3'],
    ['-F', '%10.4g', 'in.dat', '.', 'c2', 'c3/7'],
    ['-F', '%.3e', 'in.dat', '.', 'log(c1)', 'log(c1-1)'],
    ['--header=#h1\n#h2\n', '--footer=end\n', 'in.dat', '.', 'c1'],
    ['-C', '0:1:10', '.', 'c1', 'c1*2', 'c2+1'],
    ['-C', '0:0.5:3', '.', 'c1', 'sin(c1)'],
    ['-C', '0:1:2*3', '.', 'x', 'c1**2'],
    ['--header=#x\n', '-C', '0:45:360', '.', 'c1', 'sin(c1/45*atan2(1,1))'],
    ['in.dat', '.', '$s+=c2; $s', 'c1'],
    ['in.dat', '.', 'c4', 'c5', 'c1+c4'],
    ['-clean', '-b', 6, '-F', '%10.4g', 'in.dat', '.', 'c2', 'c1'],
    ['in.dat', '.', 'acos(c1/10)', 'sqrt(c3)', 'pi*c1'],
    ['in.dat', '.', '$line', 3, 7],
    ['-b=3', '-e=9', 'in.dat', '.', 'c1'],
    ['in.dat', '.', 'abc'],
    ['in.dat', '.', 'log(0)', 'c1', 'my $x=c2; $x*2'],
    ['-he=#H\n', '-foot=F\n', '-cl', 'in.dat', '.', 'c1'],
    ['-f', '%.2f', 'in.dat', '.', 'c3'],
);
for my $args (@compat) {
    my ($a) = orig($args);
    my ($b) = pcop($args);
    is($b, $a, "same as pcop-orig: @$args");
}
{
    my ($a) = orig(['-', '.', 'c1', 'c2*2'], 'in.dat');
    my ($b) = pcop(['-', '.', 'c1', 'c2*2'], 'in.dat');
    is($b, $a, 'same as pcop-orig: standard input');
    orig(['in.dat', 'p1.out', 'c2', 'c1']);
    pcop(['in.dat', 'p2.out', 'c2', 'c1']);
    is(slurp('p2.out'), slurp('p1.out'), 'same as pcop-orig: output file');
    my (undef, $err) = pcop(['in.dat', '.', 'log(0)']);
    like($err, qr/'log\(0\)': Can't take log of 0 \(printed as 0/, 'a runtime error is printed as 0, once, on stderr');
    my ($out, $e2, $st) = pcop(['in.dat', '.', 'c1+']);
    ok($st != 0 && $e2 =~ /column 'c1\+' is not valid Perl/ && $out eq '', 'a formula that is not Perl is refused before any output');
}

# ------------------------------------------------- several data files ---

spew('a.dat', "# a\n1 10 0.1\n2 20 0.2\n3 30 0.3\n");
spew('b.dat', "# b\n1 100\n2 200\n3 300\n");
spew('k.dat', "3 3000\n1 1000\n9 9\n7 7\n");
{
    my ($out) = pcop(['--noprovenance', '--in', 'a.dat', '--in', 'b.dat', '.', 'c1', 'c5/c2', 'f2.c2']);
    is($out, "1 10 100 \n2 10 200 \n3 10 300 \n", 'join: columns numbered straight through, fK.cN');
    spew('ab.dat', "1 10 0.1 1 100\n2 20 0.2 2 200\n3 30 0.3 3 300\n");
    my ($p) = orig(['ab.dat', '.', 'c1', 'c2', 'c4', 'c5/c2']);
    my ($j) = pcop(['--noprovenance', '[ab].dat', '.', 'c1', 'c2', 'c4', 'c5/c2']);
    is($j, $p, 'join of a quoted glob = pcop of the joined lines');
    my ($o2) = pcop(['[ab].dat', '.', 'c1']);
    like($o2, qr/^# pcop \S+ joined: a\.dat b\.dat\n# columns: 'c1'\n1 \n/, 'provenance lines by default when joining');
    my (undef, $err, $st) = pcop(['--in', 'a.dat', '--in', 'k.dat', '.', 'c1']);
    ok($st == 1 && $err =~ /a\.dat has 3 data lines but k\.dat has 4.*--key/s, 'join: unequal files refused, --key suggested');
    my ($k, $ke) = pcop(['--noprov', '--key=c1', '--in', 'a.dat', '--in', 'k.dat', '.', 'c1', 'c2', 'c5']);
    is($k, "1 10 1000 \n3 30 3000 \n", '--key lines rows up by value');
    like($ke, qr/1 row\(s\) of a\.dat have no matching c1/, '--key: rows without a match reported');
}
{
    my ($s) = pcop(['--noprov', '--stack', '[ab].dat', '.', 'file', 'fnb', 'c1', 'c2*2', 'lnb']);
    is($s, "# a.dat\na.dat 1 1 20 0 \na.dat 1 2 40 1 \na.dat 1 3 60 2 \n"
         . "# b.dat\nb.dat 2 1 200 0 \nb.dat 2 2 400 1 \nb.dat 2 3 600 2 \n", '--stack: one table, file names, lnb per file');
    my ($d) = pcop(['--noprov', '--stack', '--data', '[ab].dat', '.', 'c1', 'c2']);
    is($d, "# DATA dum = 1\n# TAG = a\n1 10 \n2 20 \n3 30 \n\n\n# DATA dum = 2\n# TAG = b\n1 100 \n2 200 \n3 300 \n",
       '--data: # DATA / # TAG blocks two blank lines apart');
    pcop(['--each={name}-out.txt', '[ab].dat', 'c1', 'c2*2']);
    my ($pa) = orig(['a.dat', '.', 'c1', 'c2*2']);
    my ($pb) = orig(['b.dat', '.', 'c1', 'c2*2']);
    ok(slurp('a-out.txt') eq $pa && slurp('b-out.txt') eq $pb, '--each: each file as pcop would, named by the pattern');
    my (undef, $e1, $s1) = pcop(['--each={base}', 'a.dat', 'c1']);
    ok($s1 == 1 && $e1 =~ /gives the input file a\.dat itself/, '--each refuses to overwrite its input');
    spew('x.dat', "1 2\n");
    my (undef, $e2, $s2) = pcop(['x.dat', 'x.dat', 'c1']);
    ok($s2 == 1 && $e2 =~ /x\.dat is also an input file/ && slurp('x.dat') eq "1 2\n", 'output = input refused, input kept');
}

# ------------------------------------------------------- saved fits ---

# Two blocks, as the engines write a fit: fit-results with "±err" columns
# (raw UTF-8), par-tables per block, PvalN/PminN/PmaxN/FN.
my $fit = {
    Parameters => 'a_,t', Pval0 => '2', Pmin0 => '0', Pmax0 => '10', F0 => 'Free',
    Pval1 => '3', Pmin1 => '0.1', Pmax1 => '20', F1 => 'Fixed', FitType => 'Individual',
    FitMethods => 'simp scan min', Tags => ['d1', 'd2'], SymbSize => 1,
    'fit-results' => "# TAG, Npts, chi2, dum_1, a_, \x{b1}err, t, \x{b1}err\n"
        . "d1, 20, 8.5, 300, 2.0, 0.1, 3.0, 0\nd2, 20, 6.5, 400, 4.0, 0.2, 3.0, 0\n",
    'par-tables' => [
        [{ name => 'a_', value => 2.0, err => '0.1', min => '0', max => '10', free => JSON::PP::true },
         { name => 't', value => 3.0, err => '0', min => '0.1', max => '20', free => JSON::PP::false }],
        [{ name => 'a_', value => 4.0, err => '0.2', min => '0', max => '10', free => JSON::PP::true },
         { name => 't', value => 3.0, err => '0', min => '0.1', max => '20', free => JSON::PP::false }],
    ],
};
my $enc = JSON::PP->new->utf8->canonical->indent->space_after->indent_length(2);
spew('f1.json', $enc->encode($fit));
$fit->{'fit-results'} =~ s/8\.5/9.5/;
$fit->{'fit-results'} =~ s/4\.0, 0\.2/5.0, 0.2/;
spew('f2.json', $enc->encode($fit));
{
    my ($o) = pcop(['--noprov', 'f1.json', '.', 'TAG', 'dum_1', 'a_', 'err(a_)', '1/a_', 'free(a_)', 'free(t)',
                     'pmax(t)', 'c3', 'nb', 'a_*t']);
    is($o, "d1 300 2 0.1 0.5 1 0 20 8.5 1 6 \nd2 400 4 0.2 0.25 1 0 20 6.5 2 12 \n",
       'saved fit: a row per block, names, err/pmax/free, cN = fit-results columns');
    my ($e) = pcop(['--noprov', '--err', 'f1.json', '.', 'TAG', '1/a_', 'a_*t']);
    my @r = map { [split ' '] } split /\n/, $e;
    ok(abs($r[0][2] - 0.1 / 4) < 1e-9 && abs($r[0][4] - 0.3) < 1e-6 && abs($r[1][2] - 0.2 / 16) < 1e-9,
       '--err: error after each column, fixed t counts as exact');
    my ($s) = pcop(['--noprov', '--in', 'f1.json', '--in', 'f2.json', '.', 'file', 'TAG', 'chi2']);
    is($s, "# f1.json\nf1.json d1 8.5 \nf1.json d2 6.5 \n# f2.json\nf2.json d1 9.5 \nf2.json d2 6.5 \n",
       'several saved fits one after another');
    my ($d) = pcop(['--noprov', '--diff', '--in', 'f1.json', '--in', 'f2.json', '.']);
    is($d, "# TAG name A B B-A (B-A)/A\nd1 chi2 8.5 9.5 1 0.117647\nd1 a_ 2 2 0 0\nd1 t 3 3 0 0\n"
         . "d2 chi2 6.5 6.5 0 0\nd2 a_ 4 5 1 0.25\nd2 t 3 3 0 0\n", '--diff: blocks matched by TAG');
    my (undef, $e2, $s2) = pcop(['--in', 'f1.json', '--in', 'a.dat', '.', 'c1']);
    ok($s2 == 1 && $e2 =~ /cannot be mixed/, 'saved fits and data files are not mixed');
}
{
    pcop(['--set', 'FitType=Individual', 'f1.json', 'same.json']);
    is(slurp('same.json'), slurp('f1.json'), '--set without a change gives the same file');
    my $before = slurp('f1.json');
    pcop(['--set', 'a_=2.5', '--set', 't.free=1', '--set', 'a_.max=12', '--set', 'd2:a_=4.5',
           '--set', 'FitMethods=simp min', 'f1.json', 'new.json']);
    is(slurp('f1.json'), $before, '--set leaves its input alone');
    my $n = JSON::PP->new->utf8->decode(slurp('new.json'));
    ok($n->{Pval0} eq '2.5' && $n->{F1} eq 'Free' && $n->{Pmax0} eq '12' && $n->{FitMethods} eq 'simp min',
       '--set: top-level start value, free, max, setting');
    ok($n->{'par-tables'}[0][0]{value} == 2.5 && $n->{'par-tables'}[1][0]{value} == 4.5
       && $n->{'par-tables'}[1][1]{free} && $n->{'par-tables'}[0][0]{max} eq '12',
       '--set: every block\'s table, TAG: only that block');
    my (undef, $e1, $s1) = pcop(['--set', 'd2:a_.max=3', 'f1.json', 'x.json']);
    ok($s1 == 1 && $e1 =~ /only start values/, '--set TAG:NAME.max refused (the engines do not read it)');
    my (undef, $e2, $s2) = pcop(['--set', 'nothing=1', 'f1.json', 'x.json']);
    ok($s2 == 1 && $e2 =~ /not a setting/, '--set of an unknown name refused');
    my (undef, $e3, $s3) = pcop(['--set', 'a_=abc', 'f1.json', 'x.json']);
    ok($s3 == 1 && $e3 =~ /takes a number/, '--set of a non-number start value refused');
}

# ---------------------------------------------------------- -p plots ---

# A stand-in plot-go first on PATH records its arguments and the data it was
# given, and writes the plot file, so -p is tested without OFE-Plot.
mkdir "$dir/bin";
spew("$dir/bin/plot-go", <<'SH');
#!/bin/sh
printf '%s\n' "$@" > "$PCOP_TEST_DIR/plotgo.args"
for a in "$@"; do case "$a" in *pcop-plot-*) cp "$a" "$PCOP_TEST_DIR/plotgo.data";; esac; done
for a in "$@"; do last="$a"; done
echo plot > "$last"
SH
chmod 0755, "$dir/bin/plot-go";
{
    local $ENV{PATH} = "$dir/bin:$ENV{PATH}";
    local $ENV{PCOP_TEST_DIR} = $dir;
    my ($no_p) = orig(['in.dat', '.', 'c1', 'c2', 'c3']);
    my ($o, $e) = pcop(['-p', 'nxy', 'in.dat', '.', 'c1', 'c2', 'c3']);
    is($o, $no_p, '-p: the output is pcop\'s');
    like($e, qr/plot written to in\.pdf/, '-p: plot named after the input when the output is the terminal');
    my @args = split /\n/, slurp('plotgo.args');
    is_deeply([@args[0, 2 .. 5]], ['-nxy', '-hdevice', 'PDF', '-hardcopy', '-printfile'], '-p nxy: gracebat\'s -nxy command line');
    is(slurp('plotgo.data'), "1 2 3 \n2 4 9 \n3 6 27 \n4 8 64 \n5 10 125 \n6 12 216 \n",
       '-p: the rows pcop sent to xmgrace (no comment lines inside -b..-e)');
    pcop(['-p', 'xydy', '--plotfile=e.png', '-b', 4, 'in.dat', 'res.dat', 'c1', 'c2', 'sqrt(c2)']);
    @args = split /\n/, slurp('plotgo.args');
    ok($args[0] eq '-settype' && $args[1] eq 'xydy' && $args[3] eq '-hdevice' && $args[4] eq 'PNG'
       && $args[-1] =~ m{^(?:\./)?\.pcop-\w+\.png$} && slurp('e.png') eq "plot\n" && !-e $args[-1],
       '-p xydy --plotfile=e.png: -settype, PNG device, drawn beside e.png and renamed to it');
    like(slurp('plotgo.data'), qr/^# header comment\n\@ grace line\n1 2 3\n2 4 2 \n/, '-p: lines above -b go to the plot as pcop sent them');
    unlink 'res.pdf';
    pcop(['-p', 'xy', 'in.dat', 'res.dat', 'c1', 'c2']);
    ok((split /\n/, slurp('plotgo.args'))[-1] =~ m{^(?:\./)?\.pcop-\w+\.pdf$} && slurp('res.pdf') eq "plot\n", '-p: plot named after the output file');
    pcop(['-p', 'xy', '--stack', '[ab].dat', 'st.dat', 'c1', 'c2']);
    is(slurp('plotgo.data'), "1 10 \n2 20 \n3 30 \n&\n1 100 \n2 200 \n3 300 \n", '-p --stack: one set per file');
    pcop(['-p', 'xy', '--in', 'f1.json', '--in', 'f2.json', 'fits.dat', 'dum_1', 'a_']);
    is(slurp('plotgo.data'), "300 2 \n400 4 \n&\n300 2 \n400 5 \n", '-p with saved fits: one set per fit');
    pcop(['-p', 'xy', '--each={name}-o.dat', '[ab].dat', 'c1', 'c2']);
    ok(-e 'a-o.pdf' && -e 'b-o.pdf', '-p --each: a plot per output');
    pcop(['-p', 'nxy', '-C', '0:1:3', '.', 'c1', 'c1*2']);
    is(slurp('plotgo.data'), "0 0 \n1 2 \n2 4 \n3 6 \n", '-p with -C');
    my (undef, $e1, $s1) = pcop(['-p', 'xy', 'f1.json', '.', 'TAG', 'a_']);
    ok($s1 == 1 && $e1 =~ /column TAG is text/, '-p refuses a text column');
    my (undef, $e2, $s2) = pcop(['-p', 'foo', 'in.dat', '.', 'c1']);
    ok($s2 == 1 && $e2 =~ /-p takes a set type/, '-p refuses an unknown set type');
    my (undef, $e3, $s3) = pcop(['-p', 'xy', '--plotfile=x.jpg', 'in.dat', '.', 'c1', 'c2']);
    ok($s3 == 1 && $e3 =~ /name it \.pdf/, '--plotfile refuses a format plot-go does not write');
}
{
    local $ENV{PCOP_PLOT_GO} = '';   # none (PATH, /opt/onefite-go/bin, ... not searched)
    my ($o, $e, $st) = pcop(['-p', 'xy', 'in.dat', '.', 'c1', 'c2']);
    ok($st == 0 && $e =~ /plot-go \(OFE-Plot\) not found/ && $o =~ /^# header/, '-p without plot-go: the output, and a note');
}

# ------------------------------------------------------------- --safe ---

{
    my ($s) = pcop(['--safe', 'in.dat', '.', 'sqrt(c3)+c1*2-c2/3', 'not c1>2 or c2==4', 'atan2(c1, c2)', 'log10(c1)']);
    my ($f) = pcop(['in.dat', '.', 'sqrt(c3)+c1*2-c2/3', '(!(c1>2) || c2==4)?1:0', 'atan2(c1, c2)', 'log(c1)/log(10)']);
    is($s, $f, '--safe: calculator formulas give the same values as Perl');
    my ($sp) = pcop(['--safe', '--noprov', 'f1.json', '.', 'TAG', 'err(a_)', 'a_ > 3', '0-2**2']);
    is($sp, "d1 0.1 0 -4 \nd2 0.2 1 -4 \n", '--safe: saved-fit names, comparisons, ** binds tighter than -');
    for my $bad ('system("ls")', 'c1; unlink "x"', '`ls`', '$s', 'qx(ls)', 'c1 x 3', 'open(F, ">x")', 'foo(c1)', 'c1 =~ /1/') {
        my ($o, $e, $st) = pcop(['--safe', 'in.dat', '.', $bad]);
        ok($st == 1 && $e =~ /not a formula of the OFE calculator/ && $o eq '', "--safe refuses $bad");
    }
    my (undef, $e, $st) = pcop(['--safe', '-C', '0:1:`ls`', '.', 'c1']);
    ok($st == 1 && $e =~ /not a formula of the OFE calculator/, '--safe also checks -C ranges');
}

# ------------------------------------------ existing files are never lost ---
# Codex audit 2026-12-27: each of these lost or replaced a file at 30a331c.
# An output or plot that is a file of the run (an input, by any name or
# link, or another output or plot) is refused before anything is written;
# outputs go to sibling temporary files renamed only after the whole run
# succeeded, so a refusal or an error leaves every file as it was.
{
    local $ENV{PATH} = "$dir/bin:$ENV{PATH}";   # the stand-in plot-go
    local $ENV{PCOP_TEST_DIR} = "$dir/keep";
    mkdir "$dir/keep" or die;
    chdir "$dir/keep" or die;
    my $ref = "1 2\n3 4\n";
    my $kept = sub {   # (label, [args], file => content, ...): refused, files unchanged
        my ($label, $args, %files) = @_;
        my (undef, $e, $st) = pcop($args);
        my @changed = grep { slurp($_) ne $files{$_} } sort keys %files;
        ok($st == 1 && !@changed, $label) or diag "exit $st, changed: @changed, stderr: $e";
        return $e;
    };

    spew('a.dat', $ref); spew('a-out.dat', "7 8\n");
    my $e = $kept->('--each: an output that is a later input is refused, that input kept',
        ['--noprov', '--each={name}-out.dat', '--in', 'a.dat', '--in', 'a-out.dat', 'c1', 'c2'],
        'a-out.dat' => "7 8\n", 'a.dat' => $ref);
    like($e, qr/a-out\.dat is also an input file/, '... with the reason');
    ok(!-e 'a-out-out.dat', '... and no output of the batch written');

    spew('b.dat', $ref);
    link 'b.dat', 'hard.dat' or die;
    $kept->('a hard link of the input as output is refused, the input kept',
        ['--noprov', 'b.dat', 'hard.dat', 'c1', 'c2'], 'b.dat' => $ref);
    symlink 'b.dat', 'sym.dat' or die;
    $kept->('a symbolic link to the input as output is refused',
        ['b.dat', 'sym.dat', 'c1'], 'b.dat' => $ref);
    $kept->('the input by another name (./, ../dir/) as output is refused',
        ['b.dat', '../keep/./b.dat', 'c1'], 'b.dat' => $ref);
    $kept->('--stack: a hard link of one input as output is refused',
        ['--stack', '--in', 'a.dat', '--in', 'b.dat', 'hard.dat', 'c1'], 'b.dat' => $ref, 'a.dat' => $ref);

    spew('signal.png', $ref);
    $kept->('--plotfile = the input is refused, the input kept',
        ['-p', 'xy', '--plotfile=signal.png', 'signal.png', 'res.dat', 'c1', 'c2'], 'signal.png' => $ref);
    ok(!-e 'res.dat', '... and the output not written either');
    spew('out.pdf', "previous fit\n");
    $kept->('--plotfile = the output is refused, the previous file kept',
        ['-p', 'xy', '--plotfile=out.pdf', 'b.dat', 'out.pdf', 'c1', 'c2'], 'out.pdf' => "previous fit\n");
    spew('common.pdf', "previous fit\n");
    $e = $kept->('--each: one --plotfile for every file is refused, the previous plot kept',
        ['-p', 'xy', '--each={name}.out', '--plotfile=common.pdf', '--in', 'a.dat', '--in', 'b.dat', 'c1', 'c2'],
        'common.pdf' => "previous fit\n");
    like($e, qr/plot common\.pdf twice/, '... with the reason');
    ok(!-e 'a.out' && !-e 'b.out', '... and no output of the batch written');
    spew('2.png', $ref);
    $kept->('--each: a plot that is another file\'s input is refused',
        ['-p', 'xy', '--each={name}.out', '--plotfile={n}.png', '--in', '2.png', '--in', 'a.dat', 'c1', 'c2'],
        '2.png' => $ref);

    spew('old.dat', "previous fit\n");
    $kept->('--safe: a formula that does not compile leaves the previous output',
        ['--safe', 'b.dat', 'old.dat', 'c1+'], 'old.dat' => "previous fit\n");
    $kept->('a Perl formula that does not compile leaves the previous output',
        ['b.dat', 'old.dat', 'c1+'], 'old.dat' => "previous fit\n");
    $kept->('--stack: the same', ['--stack', '--in', 'a.dat', '--in', 'b.dat', 'old.dat', 'c1+'], 'old.dat' => "previous fit\n");
    $kept->('--join: the same', ['--in', 'a.dat', '--in', 'b.dat', 'old.dat', 'c1+'], 'old.dat' => "previous fit\n");
    $kept->('saved fits: the same', ['../f1.json', 'old.dat', 'a_+'], 'old.dat' => "previous fit\n");
    $kept->('-C: the same', ['-C', '0:1:3', 'old.dat', 'c1', 'c1+'], 'old.dat' => "previous fit\n");

    spew('bad.json', "{\n");
    spew('../f1-x.dat', "previous fit\n");
    $kept->('--each: a file that fails halfway leaves the outputs already made unwritten',
        ['--each=../{name}-x.dat', '--in', '../f1.json', '--in', 'bad.json', 'a_'], '../f1-x.dat' => "previous fit\n");
    unlink '../f1-x.dat';

    spew('mode.dat', "old\n");
    chmod 0640, 'mode.dat';
    my (undef, undef, $st) = pcop(['b.dat', 'mode.dat', 'c1']);
    ok($st == 0 && ((stat 'mode.dat')[2] & 07777) == 0640 && slurp('mode.dat') =~ /^1 \n3 \n/, 'a replaced output keeps its mode');
    pcop(['b.dat', 'new.dat', 'c1']);
    is((stat 'new.dat')[2] & 07777, 0666 & ~umask, 'a new output gets the mode open gives');

    spew('target.dat', "old\n");
    symlink 'target.dat', 'via.dat' or die;
    pcop(['b.dat', 'via.dat', 'c1']);
    ok(-l 'via.dat' && slurp('target.dat') =~ /^1 \n3 \n/, 'an output that is a symbolic link is written through it, as pcop did');
    spew('shared.dat', "kept\n");
    link 'shared.dat', 'other.dat' or die;
    pcop(['b.dat', 'other.dat', 'c1']);
    ok(slurp('shared.dat') eq "kept\n" && slurp('other.dat') =~ /^1 \n3 \n/, 'an output hard-linked elsewhere is replaced, the other name keeps its contents');

    # Codex re-audit 2026-12-27: a write that fails (here a file-size limit,
    # as a full disk or a quota) ended with status 0 and a cut output in
    # place of the previous one. Now every output mode stops with status 1
    # before anything is renamed. The limit is set by the shell, SIGXFSZ
    # left as it is: pcop itself turns the signal into a write error.
    my $limited = sub {
        my ($args) = @_;
        return run(['-e', 'exec "/bin/sh", "-c", q{ulimit -f 1 || exit 125; exec "$@"}, "sh", @ARGV',
                    $^X, $NEW, @$args]);
    };
    my (undef, undef, $can) = $limited->(['--version']);
    # WSL 1 takes the limit but never enforces it: write past it to see
    my (undef, undef, $probe) = run(['-e', 'exec "/bin/sh", "-c", q{ulimit -f 1 || exit 125; exec "$@"}, "sh", @ARGV',
        $^X, '-e', '$SIG{XFSZ} = q{IGNORE}; open my $f, q{>}, q{fsize-probe} or exit 3;'
                 . ' print $f q{x} x 4096; close $f or exit 4; exit 0']);
    my $enforced = $probe != 0 || (-s 'fsize-probe' // 0) < 4096;
    unlink 'fsize-probe';
    SKIP: {
        skip 'the shell cannot set a file-size limit', 14 if $can == 125;
        skip 'this system does not enforce the file-size limit (WSL 1)', 14 unless $enforced;
        my $big = '--header=#' . ('x' x 3000) . '\n';
        my $prev = "previous fit\n";
        my $failed = sub {   # (label, [args], file => content, ...)
            my ($label, $args, %files) = @_;
            spew($_, $files{$_}) for keys %files;
            my (undef, $e, $st) = $limited->($args);
            my @changed = grep { slurp($_) ne $files{$_} } sort keys %files;
            ok($st == 1 && !@changed && $e =~ /cannot write/, $label)
                or diag "exit $st, changed: @changed, stderr: $e";
        };
        $failed->('write error: one file, the previous output kept', [$big, 'b.dat', 'old.dat', 'c1', 'c2'], 'old.dat' => $prev);
        $failed->('write error: -C', [$big, '-C', '0:1:3', 'old.dat', 'c1'], 'old.dat' => $prev);
        $failed->('write error: --join', [$big, '--in', 'a.dat', '--in', 'b.dat', 'old.dat', 'f1.c1'], 'old.dat' => $prev);
        $failed->('write error: --stack', [$big, '--stack', '--in', 'a.dat', '--in', 'b.dat', 'old.dat', 'c1'], 'old.dat' => $prev);
        $failed->('write error: saved fits', [$big, '../f1.json', 'old.dat', 'TAG', 'a_'], 'old.dat' => $prev);
        $failed->('write error: --diff', [$big, '--diff', '--in', '../f1.json', '--in', '../f2.json', 'old.dat'], 'old.dat' => $prev);
        my %bigfit = (%$fit, Notes => 'n' x 3000);
        spew('big.json', $enc->encode(\%bigfit));
        $failed->('write error: --set', ['--set', 'a_=2.5', 'big.json', 'old.json'], 'old.json' => $prev);
        $failed->('write error: -p, the output and the previous plot kept',
            [$big, '-p', 'xy', '--plotfile=old.pdf', 'b.dat', 'old.dat', 'c1', 'c2'], 'old.dat' => $prev, 'old.pdf' => $prev);
        spew('long.dat', join('', map { "$_ " . 2 * $_ . "\n" } 1 .. 1000));
        $failed->('write error: --each, a later file fails, the earlier output not replaced either',
            ['--noprov', '--each={name}-w.dat', '--in', 'a.dat', '--in', 'long.dat', 'c1', 'c2'],
            'a-w.dat' => $prev, 'long-w.dat' => $prev);
        my (undef, $e, $st) = $limited->([$big, 'b.dat', '.', 'c1']);
        ok($st == 1 && $e =~ /cannot write the standard output/, 'write error: the standard output, status 1')
            or diag "exit $st, stderr: $e";
        my (undef, undef, $ok) = $limited->(['--noprov', 'b.dat', 'small.dat', 'c1']);
        ok($ok == 0 && slurp('small.dat') eq "1 \n3 \n", 'under the same limit a small output is written');
        unlink 'old.dat', 'old.json', 'old.pdf', 'a-w.dat', 'long-w.dat', 'small.dat';
        my ($o, $e2, $s2) = run(['-e', 'exec "/bin/sh", "-c", q{ulimit -f 1 || exit 125; exec "$@"}, "sh", @ARGV',
                                $^X, $NEW, $big, 'b.dat', 'fresh.dat', 'c1']);
        ok($s2 == 1 && !-e 'fresh.dat', 'write error: a new output is not made at all');
        is(join(' ', glob('.pcop-* ../.pcop-*')), '', 'write error: no temporary file left behind');
        my (undef, undef, $s3) = pcop([$big, 'b.dat', 'unlimited.dat', 'c1']);
        ok($s3 == 0 && -s 'unlimited.dat' > 3000, 'without the limit the same run writes the file');
    }

    is(join(' ', glob('.pcop-* ../.pcop-*')), '', 'no temporary file left behind');
    chdir $dir or die;
}

done_testing();
