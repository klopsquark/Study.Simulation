# Test script to run the simulation and observe the output
# Run with: mix run test_simulation.exs

IO.puts("\n=== Starting Simulation Test ===\n")

# Wait for the application to fully start
Process.sleep(2000)

# Monitor for 10 seconds
IO.puts("Monitoring simulation for 10 seconds...\n")
Process.sleep(10_000)

IO.puts("\n=== Test Complete ===")