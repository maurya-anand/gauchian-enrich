#!/usr/bin/env perl

use strict;
use warnings;
use Test::More;
use Cwd qw(getcwd);
use File::Basename qw(basename dirname);
use File::Copy qw(copy);
use File::Spec;
use File::Temp qw(tempdir);

my $test_dir = dirname(__FILE__);
my $script = $ENV{GAUCHIAN_ENRICH} || "$test_dir/../bin/gauchian_enrich";
my $cohort = "$test_dir/cohort.tsv";

plan skip_all => "no script at $script" unless -r $script;

my $stub_dir = tempdir(CLEANUP => 1);
copy("$test_dir/transvar-stub", "$stub_dir/transvar")
    or die "cannot stage the transvar stub: $!";
chmod 0755, "$stub_dir/transvar";

sub slurp {
    my ($file) = @_;
    return '' unless -e $file;
    open(my $fh, '<', $file) or die "cannot read $file: $!";
    local $/;
    my $contents = <$fh>;
    return defined $contents ? $contents : '';
}

sub table {
    my ($file) = @_;
    return () unless -e $file;
    my @lines = split /\n/, slurp($file);
    return () unless @lines;
    my @names = split /\t/, shift(@lines), -1;

    my @rows;
    for my $line (@lines) {
        my @fields = split /\t/, $line, -1;
        my %row;
        for my $column (0 .. $#names) {
            $row{ $names[$column] } = defined $fields[$column] ? $fields[$column] : '';
        }
        push @rows, \%row;
    }
    return @rows;
}

sub run_on {
    my ($input, %option) = @_;
    my $directory = tempdir(CLEANUP => 1);
    my $errors = "$directory/stderr.txt";

    local $ENV{PATH} = "$stub_dir:$ENV{PATH}";
    local $ENV{GAUCHIAN_ENRICH_STUB_PREAMBLE} = $option{preamble} ? 1 : 0;

    open(my $previous_out, '>&', \*STDOUT) or die $!;
    open(my $previous_err, '>&', \*STDERR) or die $!;
    open(STDOUT, '>', File::Spec->devnull) or die $!;
    open(STDERR, '>', $errors) or die $!;
    my $status = system('perl', $script, '-i', $input, '-o', $directory,
                        @{ $option{arguments} || [] });
    open(STDOUT, '>&', $previous_out) or die $!;
    open(STDERR, '>&', $previous_err) or die $!;

    my $prefix = basename($input, '.tsv');
    return {
        status    => $status >> 8,
        stderr    => slurp($errors),
        annotated => [ table("$directory/$prefix.annotated.tsv") ],
        counts    => [ table("$directory/$prefix.counts.tsv") ],
        directory => $directory,
    };
}

sub rows_for {
    my ($result, $sample) = @_;
    return grep { $_->{Sample} eq $sample } @{ $result->{annotated} };
}

sub tally {
    my ($result, $variant) = @_;
    my ($row) = grep { $_->{Variant} eq $variant } @{ $result->{counts} };
    return $row ? $row->{Sample_count} : undef;
}

my $seven = run_on($cohort);

sub with_id_column {
    my ($directory) = @_;
    my $widened = "$directory/cohort_with_id.tsv";
    open(my $in, '<', $cohort) or die "cannot read $cohort: $!";
    open(my $out, '>', $widened) or die "cannot write $widened: $!";
    while (my $line = <$in>) {
        chomp $line;
        if (!length $line) {
            print $out "\n";
        }
        elsif ($. == 1) {
            print $out "$line\tID\n";
        }
        else {
            my ($sample) = split /\t/, $line;
            print $out "$line\tID_$sample\n";
        }
    }
    close $in;
    close $out;
    return $widened;
}

subtest 'the cDNA change is what reaches TransVar' => sub {
    my ($row) = rows_for($seven, 'CDNA_WITH_PROTEIN');
    is($row->{variant}, 'GBA:c.1093G>A', 'the cDNA name was queried, not the protein name');
    is($row->{transcript}, 'NM_001005741.2 (protein_coding)', 'which is the transcript canno reports');
    is($row->{POS}, '155236376', 'and the position is the one TransVar gives');
};

subtest 'an entry with no protein change is still annotated' => sub {
    my ($row) = rows_for($seven, 'CDNA_WITHOUT_PROTEIN');
    is($row->{variant}, 'GBA:c.115+1G>A', 'the intronic name reached TransVar');
    like($row->{'coordinates(gDNA/cDNA/protein)'}, qr{/\.$}, 'and it has no protein part to report');
};

subtest 'a cDNA name TransVar rejects falls back to the protein change' => sub {
    my ($row) = rows_for($seven, 'CDNA_MALFORMED');
    is($row->{variant}, 'GBA:p.Asn227Arg', 'the protein name was used after the cDNA name failed');
    isnt($row->{transcript}, '.', 'so the row carries a real transcript');
    is($row->{REF}, 'CAT', 'and the reference bases are the ones TransVar resolved');
};

subtest 'a variant TransVar cannot resolve is padded, never dropped' => sub {
    my @rows = rows_for($seven, 'UNRESOLVABLE_NAME');
    is(scalar @rows, 1, 'the sample still has a row');
    is($rows[0]->{variant}, '', 'with the appended columns left empty');
    is($rows[0]->{ALT}, '', 'all the way to the last one');
};

subtest 'one input row becomes one output row per variant' => sub {
    my @rows = rows_for($seven, 'FOUR_VARIANTS_ONE_ROW');
    is(scalar @rows, 3, 'three variants on one row produced three rows');
    is_deeply([ sort map { $_->{variant} } @rows ],
              [ sort 'GBA:L483P', 'GBA:c.1093G>A', 'GBA:c.115+1G>A' ],
              'one for each variant, from both columns');
};

subtest 'a blank line and an empty trailing column are ignored' => sub {
    is($seven->{stderr}, '', 'neither produces a warning');
    is(scalar(rows_for($seven, '')), 0, 'the blank line produced no row of its own');
    is(scalar(rows_for($seven, 'EMPTY_LAST_COLUMN')), 1, 'the short row produced exactly one');
    my @blank = grep { $_->{Variant} !~ /\S/ } @{ $seven->{counts} };
    is(scalar @blank, 0, 'and nothing was tallied under a blank variant name');
};

subtest 'a line before TransVar header is not mistaken for an annotation' => sub {
    my $noisy = run_on($cohort, preamble => 1);
    my @named = grep { $_->{Variant} =~ /protein\)/ } @{ $noisy->{counts} };
    is(scalar @named, 0, 'no variant was tallied under a column name');
    is(tally($noisy, 'p.E365K'), 2, 'and both carriers of p.E365K were still counted');
};

subtest 'samples Gauchian never assessed appear in the counts file' => sub {
    is(tally($seven, 'CN(GBA+GBAP1) = None'), 1, 'an unassessed sample is listed');
    is(tally($seven, 'CN(GBA+GBAP1) = 3'), 1, 'and so is an abnormal copy number');
    is(tally($seven, 'CN(GBA+GBAP1) = 4'), undef, 'while a normal one is not');
};

subtest 'the counts file keys on the coordinate column at either input width' => sub {
    my $eight = run_on(with_id_column(tempdir(CLEANUP => 1)));
    is(scalar @{ $eight->{annotated} }, scalar @{ $seven->{annotated} },
       'the wider input produced the same rows');

    for my $result ($seven, $eight) {
        is(tally($result, 'p.E365K'), 2, 'the protein change was tallied');
        my @regions = grep { $_->{Variant} =~ /cds_in_exon|intron_between/ } @{ $result->{counts} };
        is(scalar @regions, 0, 'and no region string became a variant');
    }
};

subtest 'a > in a variant name writes no stray file' => sub {
    my $working = tempdir(CLEANUP => 1);
    my $previous = getcwd();
    chdir $working or die "cannot enter $working: $!";
    run_on($cohort);
    chdir $previous or die "cannot return to $previous: $!";
    opendir(my $dh, $working) or die "cannot read $working: $!";
    my @stray = grep { !/^\.\.?$/ } readdir($dh);
    closedir $dh;
    is_deeply(\@stray, [], 'the working directory is untouched');
};

subtest 'either missing variant column fails before anything is written' => sub {
    my %column_at = (
        'GBAP1-like_variant_exon9-11' => 5,
        'other_unphased_variants'     => 6,
    );

    for my $name (sort keys %column_at) {
        my $directory = tempdir(CLEANUP => 1);
        my $trimmed = "$directory/without_column.tsv";
        open(my $in, '<', $cohort) or die "cannot read $cohort: $!";
        open(my $out, '>', $trimmed) or die "cannot write $trimmed: $!";
        while (my $line = <$in>) {
            chomp $line;
            my @fields = split /\t/, $line, -1;
            splice(@fields, $column_at{$name}, 1) if @fields > $column_at{$name};
            print $out join("\t", @fields), "\n";
        }
        close $in;
        close $out;

        my $result = run_on($trimmed);
        isnt($result->{status}, 0, "without $name the run exits non-zero");
        like($result->{stderr}, qr/missing column\(s\).*\Q$name\E/,
             "and stderr names $name");
        is(scalar @{ $result->{annotated} }, 0, "and no annotated rows exist without $name");
        is(scalar @{ $result->{counts} }, 0, "and no counts rows exist without $name");
    }
};

subtest 'a missing input file is an error, not a help screen' => sub {
    my $directory = tempdir(CLEANUP => 1);
    my $errors = "$directory/stderr.txt";
    open(my $previous_out, '>&', \*STDOUT) or die $!;
    open(my $previous_err, '>&', \*STDERR) or die $!;
    open(STDOUT, '>', File::Spec->devnull) or die $!;
    open(STDERR, '>', $errors) or die $!;
    my $status = system('perl', $script, '-o', $directory);
    open(STDOUT, '>&', $previous_out) or die $!;
    open(STDERR, '>&', $previous_err) or die $!;

    is($status >> 8, 1, 'it exits 1');
    like(slurp($errors), qr/Required input file/, 'with the reason on stderr');
};

done_testing();
