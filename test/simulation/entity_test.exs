defmodule Simulation.EntityTest do
  use ExUnit.Case, async: true
  
  alias Simulation.Entity

  describe "new/1" do
    test "creates entity with unique ID and timestamp" do
      entity = Entity.new(42)
      
      assert %Entity{} = entity
      assert is_binary(entity.id)
      assert byte_size(entity.id) == 8
      assert entity.created_at == 42
    end

    test "generates different IDs for different entities" do
      entity1 = Entity.new(1)
      entity2 = Entity.new(2)
      
      refute entity1.id == entity2.id
    end

    test "uses configured ID length" do
      # The default configuration uses 8 character IDs
      entity = Entity.new(0)
      assert byte_size(entity.id) == 8
    end
  end
end