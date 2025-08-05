# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

### Development
```bash
mix setup           # Install dependencies and setup assets
mix phx.server      # Start Phoenix server (http://localhost:4000)
iex -S mix phx.server  # Start with interactive shell
```

### Testing & Quality
```bash
mix test            # Run test suite
mix format          # Format code using .formatter.exs
```

### Assets
```bash
mix assets.build    # Compile Tailwind CSS and JavaScript
mix assets.deploy   # Build minified assets for production
```

## Simulation Overview

This is a **concurrent tile-based simulation** built with Elixir/Phoenix that demonstrates advanced OTP patterns and real-time web visualization.

### What It Simulates

The system simulates entity flow through a configurable grid where:
- **Entities** are spawned at source tiles and move through the grid following directional paths
- **Tiles** act as independent actors processing entities based on their type
- **Visualization** shows real-time entity movement through a 10x10 grid

### Core Architecture

#### 1. **Tile System** (`lib/simulation/tile_server.ex`)
Each tile is an independent GenServer process with:
- **State**: position `{x, y}`, type, configuration, current entity, internal counter
- **Types**:
  - `:source` - Spawns new entities at configured intervals
  - `:conveyor` - Immediately transfers entities to the next tile
  - `:delay` - Holds entities for a configured number of ticks
  - `:sink` - Consumes entities, removing them from the simulation
- **Registry**: Each tile registers itself using `{:via, Registry, {Simulation.Registry, {x, y}}}`

#### 2. **Clock System** (`lib/simulation/clock.ex`)
- Broadcasts `:tick` messages every 500ms to all registered tiles
- Maintains global step counter for entity timestamping
- Uses Registry.select to efficiently find all tile processes

#### 3. **Entity System** (`lib/simulation/entity.ex`)
- Simple data structure with unique ID and creation timestamp
- Cryptographically secure random ID generation
- Immutable - entities don't change during their lifecycle

#### 4. **Grid Management** (`lib/simulation.ex`)
- Creates tiles via DynamicSupervisor
- Provides grid state retrieval functions
- Debug utilities for inspecting system state

#### 5. **Real-time Visualization** (`lib/simulation_web/live/grid_live.ex`)
- Phoenix LiveView component subscribing to simulation events
- Updates UI on every tick showing:
  - Tile types with color coding (blue=source, red=sink, green=conveyor, yellow=delay)
  - Entity presence as black dots
  - Step counter showing simulation progress

### Message Flow

1. **Tick Broadcasting**:
   ```
   Clock → Registry → All TileServers
   ```

2. **Entity Movement**:
   ```
   Source Tile → {:try_accept_entity, entity, from_pid} → Neighbor Tile
   Neighbor Tile → {:entity_accepted} → Source Tile
   ```

3. **UI Updates**:
   ```
   TileServer → PubSub → LiveView → Browser
   ```

### Current Grid Configuration

The default 10x10 grid creates a winding path:
- Starts at top-left (0,0) with source
- Goes right across top row
- Down the right side (with delay at 9,3)
- Left across bottom (with delay at 5,9)
- Up the left side
- Inward to center where sink is located at (3,2)

Total of 42 active tiles forming the path.

## Refactoring Analysis

### 1. Code Organization Issues

**Current Problems:**
- Mixed concerns in Application module (supervision + grid creation)
- Hardcoded grid configurations
- No clear separation between business logic and infrastructure
- Multiple approaches to retrieve grid state

**Recommendations:**
- Extract grid configurations to dedicated module
- Create GridManager for lifecycle management
- Implement proper module structure with core/, config/, managers/ directories
- Standardize grid state retrieval approach

### 2. Performance Bottlenecks

**Current Problems:**
- Synchronous GenServer.call for every tile state request
- Registry.select operations on every tick and LiveView update
- Excessive IO.puts debug statements impacting performance
- No caching mechanism for grid state

**Recommendations:**
- Implement ETS-based state cache
- Use PubSub for batch state updates instead of polling
- Create proper logging system with debug levels
- Cache grid state between ticks when no changes occur

### 3. Maintainability Concerns

**Current Problems:**
- Complex pattern matching in handle_cast/2
- Magic numbers throughout (delays, intervals, sizes)
- Inconsistent error handling patterns
- Limited modularity in tile behaviors

**Recommendations:**
- Extract constants to configuration module
- Implement behavior protocol for different tile types
- Standardize error handling with Result pattern
- Break down complex handlers into smaller functions

### 4. Missing Abstractions

**Current Problems:**
- No command pattern for grid operations
- Missing supervisor strategies for fault tolerance
- No event sourcing for replay capability
- Limited extensibility for new tile types

**Recommendations:**
- Implement Command pattern for all grid operations
- Add proper supervisor strategies with restart limits
- Create event log for debugging and replay
- Use protocol-based design for tile behaviors

### 5. Testing Gaps

**Current Problems:**
- No simulation-specific tests
- No property-based testing for edge cases
- No integration tests for full simulation flow
- No performance benchmarks

**Recommendations:**
- Add comprehensive unit tests for each module
- Implement property-based tests for grid configurations
- Create integration tests for entity lifecycle
- Add benchmarks for tick processing and state updates

### 6. Future Enhancement Opportunities

**Potential Features:**
- **Multiple entity types** with different behaviors
- **Dynamic grid reconfiguration** during runtime
- **Save/load simulation state** for persistence
- **Performance metrics** dashboard
- **Path optimization** algorithms
- **Multiple sources/sinks** with routing logic
- **Entity priorities** and queuing at tiles
- **Visual path editor** for grid configuration
- **Simulation speed control** from UI
- **Event replay** system for debugging

### 7. Configuration Management

**Recommendations:**
- Move all hardcoded values to application config
- Support runtime configuration updates
- Add environment-specific configurations
- Create configuration validation module

### 8. Error Handling Improvements

**Recommendations:**
- Define custom exception types
- Implement circuit breaker for tile failures
- Add fallback mechanisms for entity transfers
- Improve error reporting and recovery

## Development Best Practices

When modifying this codebase:

1. **Maintain Process Isolation**: Each tile should remain independent
2. **Use Message Passing**: Never share state directly between tiles
3. **Follow OTP Principles**: Leverage supervisors, use standard behaviors
4. **Keep LiveView Thin**: Business logic belongs in simulation modules
5. **Test Concurrency**: Ensure race conditions are handled
6. **Document Message Protocols**: Clear documentation for all cast/call patterns