defmodule Fw.PianobarDaemon do
  use GenServer

  alias Fw.PianobarInput

  require Logger

  @pianobar_bin "/root/pianobar/pianobar"
  @pianobar_lib "/root/pianobar/lib"

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def send_command(command) do
    GenServer.cast(__MODULE__, {:command, command})
  end

  def change_station(station_number) do
    GenServer.cast(__MODULE__, {:change_station, station_number})
  end

  @impl GenServer
  def init(_opts) do
    port =
      Port.open({:spawn_executable, @pianobar_bin}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:env, [{~c"LD_LIBRARY_PATH", ~c"#{@pianobar_lib}"}]}
      ])

    Logger.info("Pianobar started")
    {:ok, %{port: port, input: %PianobarInput{}}}
  end

  @impl GenServer
  def handle_cast({:change_station, station_number}, state) do
    {:noreply, send_input(state, PianobarInput.change_station(state.input, station_number))}
  end

  def handle_cast({:command, command}, state) do
    {:noreply, send_input(state, PianobarInput.command(state.input, command))}
  end

  @impl GenServer
  def handle_info({port, {:data, data}}, %{port: port} = state) do
    data
    |> String.split("\n", trim: true)
    |> Enum.each(fn line ->
      line = String.replace(line, ~r/\e\[[0-9;]*[a-zA-Z]/, "")

      if line != "" do
        Logger.debug("pianobar: #{line}")
      end
    end)

    {:noreply, send_input(state, PianobarInput.output(state.input, data))}
  end

  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    Logger.error("Pianobar exited with status #{status}")
    {:stop, {:pianobar_exit, status}, state}
  end

  defp send_input(state, {data, input}) do
    if data != "", do: Port.command(state.port, data)
    %{state | input: input}
  end
end
