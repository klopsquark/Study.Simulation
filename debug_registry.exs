# Debug script to check Registry
# Run with: mix run debug_registry.exs

IO.puts("\n=== Registry Debug ===\n")

# Method 1: Check all registered names
IO.puts("Method 1 - Using Registry.select:")
result = Registry.select(Simulation.Registry, [{{:"$1", :"$2", :_}, [], [{{:"$1", :"$2"}}]}])
IO.puts("Found #{length(result)} entries:")
Enum.each(result, fn {key, pid} ->
  IO.puts("  #{inspect(key)} -> #{inspect(pid)}")
end)

IO.puts("\nMethod 2 - Direct lookup of known tiles:")
known_tiles = [{0, 0}, {0, 1}, {0, 2}, {1, 0}, {1, 2}, {2, 0}, {2, 1}, {2, 2}]
Enum.each(known_tiles, fn coord ->
  case Registry.lookup(Simulation.Registry, coord) do
    [{pid, _}] -> IO.puts("  #{inspect(coord)} -> #{inspect(pid)}")
    [] -> IO.puts("  #{inspect(coord)} -> NOT FOUND")
  end
end)

IO.puts("\nMethod 3 - Check if Clock is running:")
case Process.whereis(Simulation.Clock) do
  nil -> IO.puts("Clock is NOT running")
  pid -> IO.puts("Clock is running at #{inspect(pid)}")
end