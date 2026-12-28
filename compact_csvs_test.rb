# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "compact_csvs"

class CompactCsvsTest < Minitest::Test
  def setup
    @dir = Dir.mktmpdir
    @input = File.join(@dir, "input")
    @output = File.join(@dir, "compact")
    Dir.mkdir(@input)
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_compacts_multiple_files_and_reports_omissions
    File.write(File.join(@input, "books.csv"),
               "id,unused,title,late\n1,NULL,\" A, B \",\n2,  ,C,\n3,,D,yes\n")
    File.write(File.join(@input, "notes.CSV"),
               "note,unused\n\"two  words\r\nnext\",NULL\n")
    File.write(File.join(@input, "headers.csv"), "name,number\n")
    File.write(File.join(@input, "empty.csv"), "a,b\n ,NULL\n")

    capture_io{ Compacter.new(input: @input, output: @output).compact }

    assert_equal ["books.csv", "notes.CSV"], Dir.children(@output).sort
    assert_equal [%w[id title late], ["1", "A, B", nil], ["2", "C", nil],
                  ["3", "D", "yes"]], CSV.read(File.join(@output, "books.csv"))
    assert_equal [["note"], ["two words%CRLF%next"]],
                 CSV.read(File.join(@output, "notes.CSV"))
    log = File.read(File.join(@dir, "compact_csvs.log"))
    assert_includes log, "2 empty tables"
    assert_includes log, "books.csv : 3 of 4 columns"
    assert_includes log, "books.csv\tunused"
    assert_includes log, "notes.CSV\tunused"
  end

  def test_same_directory_does_not_truncate_input_before_reading
    file = File.join(@input, "data.csv")
    File.write(file, "a,b,c\n1,,3\n2,,4\n")
    capture_io{ Compacter.new(input: @input, output: @input).compact }
    assert_equal [%w[a c], %w[1 3], %w[2 4]], CSV.read(file)
  end
end
