defmodule Fw.PianobarInput do
  @moduledoc """
  Decides what to type into pianobar.

  Pianobar reads single-key commands and prompt answers from the same input. While it shows its
  station prompt, which it does at startup and after the `s` command, a command key is taken as
  text for the prompt. So this follows pianobar's output to know when the prompt is showing.

  Each function returns the data to send to pianobar, and the new state.
  """

  @station_prompt "Select station: "
  # Ctrl-U, drops whatever was typed at the prompt so far
  @clear_line <<21>>

  # line: pianobar's output since the last line break
  # at_prompt: whether the station prompt is waiting for an answer
  # station: the station to answer with once the prompt we asked for shows up
  # held: commands to send after that answer
  defstruct line: "", at_prompt: false, station: nil, held: []

  @doc "Sends a command key, closing the station prompt first if it is showing."
  def command(%__MODULE__{station: nil, at_prompt: true} = input, command) do
    {[@clear_line, "\n", command], %{input | at_prompt: false}}
  end

  def command(%__MODULE__{station: nil} = input, command), do: {command, input}

  def command(%__MODULE__{} = input, command) do
    {"", %{input | held: [input.held, command]}}
  end

  @doc "Selects a station, opening the station prompt first if needed."
  def change_station(%__MODULE__{at_prompt: true} = input, station) do
    {answer(station), %{input | at_prompt: false}}
  end

  def change_station(%__MODULE__{station: nil} = input, station) do
    {"s", %{input | station: station}}
  end

  def change_station(%__MODULE__{} = input, station), do: {"", %{input | station: station}}

  @doc "Takes in output from pianobar, and answers the station prompt if a station is waiting."
  def output(%__MODULE__{} = input, data) do
    line = (input.line <> data) |> String.split(["\n", "\r"]) |> List.last()
    input = %{input | line: line}

    cond do
      not prompt?(line) ->
        {"", input}

      input.station == nil ->
        {"", %{input | at_prompt: true}}

      true ->
        {[answer(input.station), input.held], %{input | station: nil, held: []}}
    end
  end

  defp answer(station), do: [@clear_line, to_string(station), "\n"]

  defp prompt?(line) do
    line |> String.replace(~r/\e\[[0-9;]*[a-zA-Z]/, "") |> String.ends_with?(@station_prompt)
  end
end
