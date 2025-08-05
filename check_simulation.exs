# Script to check simulation state
# Run with: mix run check_simulation.exs

IO.puts("\n=== Checking Simulation State ===\n")

# Check registry
IO.puts("Checking Registry...")
Simulation.debug_registry()

# Wait a moment
Process.sleep(1000)

# Check grid state
IO.puts("\nChecking Grid State...")
grid_state = Simulation.get_grid_state_alt()
IO.puts("Grid has #{map_size(grid_state)} tiles")

Enum.each(grid_state, fn {coord, tile} ->
  occupied = if tile.occupied_by, do: "occupied by #{tile.occupied_by.id}", else: "empty"
  IO.puts("  #{inspect(coord)} - #{tile.type} - #{occupied}")
end)

# Subscribe to events briefly
IO.puts("\nSubscribing to events for 5 seconds...")
Phoenix.PubSub.subscribe(Simulation.PubSub, "sim_events")

receive do
  {:tick, count} -> IO.puts("Received tick #{count}")
  {:entity_spawned, payload} -> IO.puts("Entity spawned: #{inspect(payload)}")
  {:entity_moved, payload} -> IO.puts("Entity moved: #{inspect(payload)}")
  {:entity_consumed, payload} -> IO.puts("Entity consumed: #{inspect(payload)}")
after
  5000 -> IO.puts("No events received in 5 seconds")
end