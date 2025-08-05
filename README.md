# Simulation

## Core Idea: A Process Per Tile

Each tile on your 2D grid will be a GenServer. This design is powerful because:

1. Concurrency: Every tile runs concurrently, processing its logic (delaying, forwarding, etc.) in parallel.
2. State Isolation: Each tile's state (its type, configuration, and whether it's occupied) is encapsulated within its
   process, preventing race conditions.
3. The "One Entity" Constraint: A GenServer processes messages sequentially from its mailbox. This naturally enforces
   your most important constraint. If a tile process is busy handling an entity, it cannot simultaneously process a
   message to accept a new one. The new request simply waits in the process's mailbox.

## The Key Components

Your simulation will be built from four main components:

1. The Tile Process (TileServer): A GenServer representing a single tile on the grid.
2. The Entity (Entity): A simple struct to hold data about a moving item.
3. The Process Registry: A Registry to map grid coordinates (e.g., {x, y}) to process IDs (pid).
4. The Simulation Clock (Clock): A process that orchestrates the simulation by broadcasting a "tick" to all tiles
   simultaneously.

### 1. The TileServer GenServer

This is the heart of your simulation. Each TileServer will manage its own state and behavior.

**State:** The state of a TileServer could look like this:

```elixir
%{
id: {x, y},           # The tile's coordinates
type: :conveyor,      # :source, :sink, :delay, or :conveyor
config: %{            # Behavior-specific configuration
direction: :forward,  # For :conveyor
delay_time: 5,        # For :delay
spawn_interval: 10    # For :source
},
occupied_by: nil,     # `nil` or the `Entity` struct currently on the tile
internal_counter: 0   # For tracking delays or spawn intervals
}
```

Message Handling (handle_cast): The TileServer will primarily react to two asynchronous messages:

* {:tick, step_count}: Sent by the Clock. This triggers the tile's main logic for the current simulation step.
* {:try_accept_entity, entity, from_pid}: Sent by a neighboring tile attempting to move an entity onto this tile.

### 2. The Simulation Flow on a tick

The magic happens when the Clock broadcasts the :tick message to all tiles. Here's how different tile types would react:

#### Source Tile

* On :tick: If occupied_by is nil and its internal spawn timer is ready, it generates a new Entity and sets occupied_by to
this new entity.

#### Delay/Conveyor Tile

* On :tick: If occupied_by contains an entity:

1. It checks if the entity is ready to move (e.g., its delay counter has finished).
2. If ready, it calculates the coordinates of the target neighbor tile based on its config (e.g., {x, y+1} for forward).
3. It looks up the neighbor's pid in the Registry using the calculated coordinates.
4. It sends a message to the neighbor: GenServer.cast(neighbor_pid, {:try_accept_entity, my_entity, self()}).
5. Crucially, it does not clear its own occupied_by state yet.

#### Sink Tile

* On :tick: It does nothing. It only reacts to being given an entity.

### 3. The Handoff: Ensuring Single Occupancy 🤝

This is the critical synchronization step that leverages Elixir's message passing.

When a TileServer (let's call it Tile_B) receives {:try_accept_entity, entity, from_pid} from Tile_A:

* If Tile_B.state.occupied_by is nil:

  1. It's free! It accepts the entity, updating its own state: occupied_by: entity.
  2. It sends a confirmation back to the sender: GenServer.cast(from_pid, {:entity_accepted}).
  3. If Tile_B is a sink, it processes the entity and immediately sets its occupied_by back to nil.

* If Tile_B.state.occupied_by is NOT nil:

  1. It's occupied and cannot accept. It simply does nothing. The request is ignored.

When Tile_A (the original sender) receives the {:entity_accepted} message:

* It knows the handoff was successful and can now safely clear its own state: occupied_by: nil.

If Tile_A does not receive an {:entity_accepted} message (because the neighbor was busy), it will simply try again on
the next :tick. This creates a natural "back-pressure" in the system.

## Implementation Outline

1. Supervisor Setup: Create a main Application supervisor. This supervisor will start and manage the Registry and the
   Clock process. It will also start a DynamicSupervisor responsible for all the TileServer processes.

2. Grid Initialization: Write a function that iterates through your desired grid dimensions (width x height). For each
   {x, y} coordinate, it starts a TileServer process under the DynamicSupervisor and registers it in the Registry with
   its coordinates as the key.

```elixir
# In your supervisor or a dedicated setup module
def start_grid(width, height) do
for x <- 0..width-1, y <- 0..height-1 do
# config is the specific configuration for this tile
config = load_tile_config(x, y)
{:ok, pid} = DynamicSupervisor.start_child(MySim.TileSupervisor, {TileServer, config})
Registry.register(MySim.Registry, {x, y}, pid)
end
end
```

3. Clock Process: The Clock process runs a loop (e.g., using Process.send_after/3). In each loop iteration, it
   broadcasts the tick message to all registered tiles. Registry.dispatch/3 is highly efficient for this.

```elixir
# In the Clock process
def handle_info(:tick, state) do
# Broadcast to all registered TileServers
Registry.dispatch(MySim.Registry, :tick_topic, fn entries ->
for {pid, _} <- entries, do: GenServer.cast(pid, {:tick, state.step_count})
end)
# Schedule the next tick
Process.send_after(self(), :tick, @tick_interval_ms)
{:noreply, %{state | step_count: state.step_count + 1}}
end
```

### Visualisation

The simulation will publish events using Phoenix.PubSub, and the LiveView will subscribe to these events to update the UI. This creates a clean boundary for easier maintenance.

## Summary of Benefits of this Approach

Scalability: Your simulation can run on a single core or be distributed across all available CPU cores with no change to
the code, thanks to the BEAM VM. 🚀

Fault Tolerance: If a single tile process crashes due to a bug, the DynamicSupervisor can restart it in its initial
state, preventing the entire simulation from failing.

Clarity: The code directly models the problem domain. A tile is a process. Moving an entity is sending a message. The
logic is clean and contained.

## Notes

To start your Phoenix server:

* Run `mix setup` to install and setup dependencies
* Start Phoenix endpoint with `mix phx.server` or inside IEx with `iex -S mix phx.server`

Now you can visit [`localhost:4000`](http://localhost:4000) from your browser.

Ready to run in production? Please [check our deployment guides](https://hexdocs.pm/phoenix/deployment.html).

### Learn more

* Official website: https://www.phoenixframework.org/
* Guides: https://hexdocs.pm/phoenix/overview.html
* Docs: https://hexdocs.pm/phoenix
* Forum: https://elixirforum.com/c/phoenix-forum
* Source: https://github.com/phoenixframework/phoenix
