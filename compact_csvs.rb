# frozen_string_literal: true

# Usage:
#   First change any variables in "project-specific variables that may need to
#     be changed". Then run:
#     ruby compact_csvs.rb
#
#  Assuming the `compact_path` variable = `/data/project/pp/csv_compact`, a
#    log file will be written to: /data/project/pp/compact_csvs.log

require "bundler/inline"
require "fileutils"
require "pathname"
require "tempfile"

gemfile do
  source "https://rubygems.org"
  gem "csv"
  gem "pry"
end

# -=-=-=-=-=-=-=-=-=-=-
# project-specific variables that may need to be changed
# -=-=-=-=-=-=-=-=-=-=-

# path to directory containing CSV files derived from PastPerfect DB
orig_path = "~/data/umich/tables"

# path to directory in which to save compact CSVs
compact_path = "~/data/umich/csv_compact"

# -=-=-=-=-=-=-=-=-=-=-
# end of project-specific variables that may need to be changed
# -=-=-=-=-=-=-=-=-=-=-

CSV::Converters[:stripplus] = lambda { |s|
  begin
    if s.nil?
      nil
    elsif s == "NULL"
      nil
    else
      s = s.strip
        .gsub(/  +/, " ")
        .sub(/,$/, "")
        .gsub("\r\n", "%CRLF%")
        .strip

      s.empty? ? nil : s
    end
  rescue ArgumentError
    s
  end
}

class Compacter
  attr_reader :orig, :logpath, :output

  def initialize(input:, output:)
    @input, @output = File.expand_path(input), File.expand_path(output)
    @orig = OrigFiles.new(@input)
    FileUtils.mkdir(@output) unless Dir.exist?(@output)
    @logpath = "#{Pathname.new(@output).dirname}/compact_csvs.log"
  end

  def compact
    report_empty_tables
    write_populated_tables
    columns_omitted_report
  end

  private

  def report_empty_tables
    empties = orig.empty_files
    return if empties.empty?

    File.open(logpath, "w") do |log|
      log << "#{empties.length} empty tables will not be rewritten "\
        "as compact:\n"
      empties.each{ |table| log << "#{table.name}\n" }
      log << "\n"
    end
  end

  def write_populated_tables
    File.open(logpath, "a") do |log|
      log << "\n\nCOMPACTED FILE SUMMARY\n"
      orig.populated_files.each do |file|
        file.write_compact(output)
        log << "#{file.summarize_compaction}\n"
      end
      log << "\n"
    end
  end

  def columns_omitted_report
    File.open(logpath, "a") do |log|
      log << "\n\nOMITTED COLUMN DETAILS\n"
      orig.populated_files.each do |file|
        file.empty_columns.each{ |col| log << "#{file.name}\t#{col}\n" }
      end
    end
  end
end

class OrigFiles
  attr_reader :path

  def initialize(path)
    @path = Pathname.new(File.expand_path(path))
  end

  def files
    @files ||= build_files
  end

  def empty_files
    @empty_files ||= files.select(&:empty_table?)
  end

  def populated_files
    @populated_files ||= files.select(&:populated_table?)
  end

  private

  def build_files
    filepaths = path.children.select{ |child| child.extname.downcase == ".csv" }
    files = []
    filepaths.each{ |path| files << CsvFile.new(path) }
    files
  end
end

class CsvFile
  OPTIONS = {
    headers: true, converters: [:stripplus], skip_blanks: true, empty_value: nil
  }.freeze

  attr_reader :path, :name, :column_names, :empty_columns, :populated_columns

  def initialize(path)
    @path = path
    @name = path.basename
    scan_columns
  end

  def empty_table?
    populated_columns.empty?
  end

  def populated_table?
    !empty_table?
  end

  def summarize_compaction
    "#{name} : #{populated_columns.length} of #{column_names.length} columns "\
      "written to new file (#{empty_columns.length} empty columns omitted)"
  end

  def write_compact(dir)
    outpath = File.join(dir, name)
    if File.identical?(path, outpath)
      # Keep the source readable until the second pass has finished.
      Tempfile.create do |tmp|
        write_rows(tmp)
        tmp.rewind
        IO.copy_stream(tmp, outpath)
      end
    else
      File.open(outpath, "w"){ |out| write_rows(out) }
    end
    puts summarize_compaction
  end

  private

  # Keep only column metadata between passes. A column can first be
  # populated on the very last row, so we cannot write the header yet.
  def scan_columns
    puts "Parsing #{name}..."
    populated = []
    @column_names = []
    CSV.foreach(path, **OPTIONS) do |row|
      @column_names = row.headers if row.size > column_names.size
      row.fields.each_with_index do |value, index|
        populated[index] = true unless value.nil? || value.empty?
      end
    end

    @indices, omitted = column_names.each_index.partition{ |i| populated[i] }
    @populated_columns = column_names.values_at(*@indices)
    @empty_columns = column_names.values_at(*omitted)
  end

  def write_rows(out)
    csv = CSV.new(out)
    csv << populated_columns
    CSV.foreach(path, **OPTIONS) do |row|
      csv << row.fields.values_at(*@indices)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  Compacter.new(input: orig_path, output: compact_path).compact
end
