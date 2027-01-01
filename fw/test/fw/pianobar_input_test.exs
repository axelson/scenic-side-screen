defmodule Fw.PianobarInputTest do
  use ExUnit.Case, async: true

  alias Fw.PianobarInput

  @prompt "\e[2K[?] Select station: "
  @clear_line <<21>>

  defp at_prompt do
    {"", input} = PianobarInput.output(%PianobarInput{}, "\e[2K\t 0)     Jazz\n" <> @prompt)
    input
  end

  defp send_command(input, command) do
    {data, input} = PianobarInput.command(input, command)
    {IO.iodata_to_binary(data), input}
  end

  defp change_station(input, number) do
    {data, input} = PianobarInput.change_station(input, number)
    {IO.iodata_to_binary(data), input}
  end

  defp output(input, data) do
    {data, input} = PianobarInput.output(input, data)
    {IO.iodata_to_binary(data), input}
  end

  test "answers the station prompt pianobar shows at startup" do
    assert {@clear_line <> "53\n", _} = change_station(at_prompt(), "53")
  end

  test "a command at the prompt cancels it, so the command isn't typed into it" do
    assert {@clear_line <> "\nP", input} = send_command(at_prompt(), "P")
    assert {"S", input} = send_command(input, "S")
    assert {"s", input} = change_station(input, "53")
    assert {@clear_line <> "53\n", _} = output(input, "\n" <> @prompt)
  end

  test "answers again when pianobar repeats the prompt after a number it doesn't know" do
    {_, input} = change_station(at_prompt(), "999")
    {"", input} = output(input, "999\n" <> @prompt)
    assert {@clear_line <> "61\n", _} = change_station(input, "61")
  end

  test "opens the prompt and waits for it when pianobar is playing" do
    assert {"s", input} = change_station(%PianobarInput{}, "53")
    assert {"", input} = output(input, "\e[2K\t53)     Legends\n")
    assert {@clear_line <> "53\n", input} = output(input, @prompt)
    assert {"", input} = output(input, "53\n")
    assert {"P", _} = send_command(input, "P")
  end

  test "the last station chosen before the prompt opens wins" do
    {"s", input} = change_station(%PianobarInput{}, "53")
    assert {"", input} = change_station(input, "61")
    assert {@clear_line <> "61\n", _} = output(input, @prompt)
  end

  test "commands sent while the prompt is opening follow the station, in order" do
    {"s", input} = change_station(%PianobarInput{}, "53")
    assert {"", input} = send_command(input, "S")
    assert {"", input} = send_command(input, "P")
    assert {@clear_line <> "53\nSP", input} = output(input, @prompt)
    assert {"n", _} = send_command(input, "n")
  end

  test "recognizes a prompt split across reads" do
    {"", input} = output(%PianobarInput{}, "\e[2K[?] Select st")
    {"", input} = output(input, "ation: ")
    assert {@clear_line <> "53\n", _} = change_station(input, "53")
  end

  test "keeps only the current line of output" do
    {"", input} = output(%PianobarInput{}, "\e[2K#   -01:00/02:00\r\e[2K#   -00:59/02:00\r")
    assert input.line == ""
  end
end
