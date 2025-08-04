defmodule Simulation.Clock do
  @moduledoc """
  A GenServer that broadcasts a "tick" at a regular interval to all tiles.
  """
  use GenServer

  @tick_interval_ms 500

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    state = %{step_count: 0}
    Process.send_after(self(), :tick, @tick_interval_ms)
    {:ok, state}
  end

  @impl true
  def handle_info(:tick, state) do
    Process.send_after(self(), :tick, @tick_interval_ms)
    broadcast_tick(state)
    {:noreply, %{state | step_count: state.step_count + 1}}
  end

  defp broadcast_tick(state) do
    step = state.step_count
    Phoenix.PubSub.broadcast(Simulation.PubSub, "sim_events", {:tick, step})

    Registry.dispatch(Simulation.Registry, :tiles, fn entries ->
      for {pid, _} <- entries, do: GenServer.cast(pid, {:tick, step})
    end)
  end
end
