defmodule Simulation.SimulationCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up the simulation system.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      import Simulation.SimulationCase
      alias Simulation.Config.{Simulation, Grid}
    end
  end

  setup _tags do
    # Ensure clean Registry state
    ensure_stopped(Simulation.Registry)
    ensure_stopped(Simulation.TileSupervisor)
    ensure_stopped(Simulation.Clock)
    
    # Start required processes
    {:ok, _} = Registry.start_link(keys: :unique, name: Simulation.Registry)
    {:ok, _} = DynamicSupervisor.start_link(name: Simulation.TileSupervisor, strategy: :one_for_one)
    
    on_exit(fn ->
      ensure_stopped(Simulation.Registry)
      ensure_stopped(Simulation.TileSupervisor)
      ensure_stopped(Simulation.Clock)
    end)
    
    :ok
  end

  @doc """
  Helper to ensure a process is stopped.
  """
  def ensure_stopped(name) do
    if pid = Process.whereis(name) do
      Process.exit(pid, :kill)
      # Wait a bit for the process to terminate
      Process.sleep(10)
    end
  end

  @doc """
  Creates a simple test grid for testing.
  """
  def create_test_grid(tiles \\ nil) do
    tiles = tiles || [
      [id: {0, 0}, type: :source, config: %{direction: :east, spawn_interval: 3}],
      [id: {1, 0}, type: :conveyor, config: %{direction: :east}],
      [id: {2, 0}, type: :sink, config: %{}]
    ]
    
    Simulation.create_grid(tiles)
  end

  @doc """
  Waits for a tile to be registered in the Registry.
  """
  def wait_for_tile(id, timeout \\ 1000) do
    wait_until(fn ->
      case Registry.lookup(Simulation.Registry, id) do
        [{_pid, _}] -> true
        [] -> false
      end
    end, timeout)
  end

  @doc """
  Gets the state of a specific tile.
  """
  def get_tile_state(id) do
    case Registry.lookup(Simulation.Registry, id) do
      [{pid, _}] -> GenServer.call(pid, :get_state)
      [] -> nil
    end
  end

  @doc """
  Waits until a condition becomes true or timeout.
  """
  def wait_until(fun, timeout \\ 1000, interval \\ 10) do
    start_time = System.monotonic_time(:millisecond)
    
    Stream.interval(interval)
    |> Enum.reduce_while(false, fn _, _ ->
      if fun.() do
        {:halt, true}
      else
        elapsed = System.monotonic_time(:millisecond) - start_time
        if elapsed > timeout do
          {:halt, false}
        else
          {:cont, false}
        end
      end
    end)
  end

  @doc """
  Sends a tick to all registered tiles.
  """
  def send_tick(step \\ 0) do
    pids = Registry.select(Simulation.Registry, [{{:"$1", :"$2", :_}, [], [:"$2"]}])
    Enum.each(pids, fn pid ->
      GenServer.cast(pid, {:tick, step})
    end)
  end
end