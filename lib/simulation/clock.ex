defmodule Simulation.Clock do
  @moduledoc """
  A GenServer that broadcasts a "tick" at a regular interval to all tiles.
  """
  use GenServer
  require Logger
  
  alias Simulation.Config.Simulation, as: SimConfig

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    config = SimConfig.clock_config()
    state = %{
      step_count: 0,
      tick_interval: config[:tick_interval],
      enabled: config[:enabled]
    }
    
    if state.enabled do
      Process.send_after(self(), :tick, state.tick_interval)
    end
    
    {:ok, state}
  end

  @impl true
  def handle_info(:tick, state) do
    if state.enabled do
      Process.send_after(self(), :tick, state.tick_interval)
      broadcast_tick(state)
    end
    {:noreply, %{state | step_count: state.step_count + 1}}
  end

  defp broadcast_tick(state) do
    step = state.step_count
    pubsub_config = SimConfig.pubsub_config()
    Phoenix.PubSub.broadcast(Simulation.PubSub, pubsub_config[:topic], {:tick, step})

    # Get all registered processes and send them a tick
    # Use a safer approach that doesn't fail if registry is empty
    try do
      registry_name = SimConfig.get(:registry, :name)
      case Registry.select(registry_name, [{{:"$1", :"$2", :_}, [], [:"$2"]}]) do
        [] -> 
          if rem(step, 10) == 0 do
            Logger.debug("Clock tick #{step}: No tiles registered in Registry")
          end
          :ok
        pids ->
          if rem(step, 10) == 0 do
            Logger.debug("Clock tick #{step}: Broadcasting to #{length(pids)} tiles")
          end
          Enum.each(pids, fn pid ->
            GenServer.cast(pid, {:tick, step})
          end)
      end
    rescue
      error ->
        Logger.error("Clock broadcast error: #{inspect(error)}")
        :ok
    end
  end
end