defmodule Fw.Display do
  @moduledoc """
  Brings up the official Raspberry Pi 7" DSI display before Scenic starts.

  Under the `vc4-kms-dsi-7inch` overlay the TC358762 bridge driver doesn't bind
  to its MIPI-DSI device at boot, so vc4 never creates `/dev/fb0`. Binding it
  by hand completes the DRM device. Scenic's `cairo-fb` driver exits if
  `/dev/fb0` is missing when it starts, so this waits for the framebuffer too.

  The bind fails with `:eagain` until the panel's own driver is ready, which
  varies from boot to boot, so it's retried.

  See docs/rpi3-7inch-display-experiments.md.
  """
  require Logger

  @bridge_device "3f700000.dsi.0"
  @bridge_path "/sys/bus/mipi-dsi/devices/#{@bridge_device}"
  @bridge_bind "/sys/bus/mipi-dsi/drivers/tc358762/bind"
  @framebuffer "/dev/fb0"
  @timeout_ms 15_000
  @poll_ms 100

  def ensure_ready do
    with :ok <- wait_for(@bridge_path, "DSI bridge device"),
         :ok <- bind_bridge(),
         :ok <- wait_for(@framebuffer, "framebuffer") do
      Logger.info("[Fw.Display] display ready")
    end
  end

  defp bind_bridge(waited \\ 0) do
    if File.exists?(Path.join(@bridge_path, "driver")) do
      :ok
    else
      case File.write(@bridge_bind, @bridge_device) do
        :ok ->
          Logger.info("[Fw.Display] bound tc358762 to #{@bridge_device}")

        {:error, :eagain} when waited < @timeout_ms ->
          Process.sleep(@poll_ms)
          bind_bridge(waited + @poll_ms)

        {:error, reason} ->
          Logger.error("[Fw.Display] failed to bind tc358762: #{inspect(reason)}")
          {:error, reason}
      end
    end
  end

  defp wait_for(path, what, waited \\ 0)

  defp wait_for(path, what, waited) when waited >= @timeout_ms do
    if File.exists?(path) do
      :ok
    else
      Logger.error("[Fw.Display] #{what} #{path} did not appear within #{@timeout_ms}ms")
      {:error, :timeout}
    end
  end

  defp wait_for(path, what, waited) do
    if File.exists?(path) do
      :ok
    else
      Process.sleep(@poll_ms)
      wait_for(path, what, waited + @poll_ms)
    end
  end
end
