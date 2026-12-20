defmodule ExCredentials.LookupTest do
  use ExUnit.Case, async: true

  alias ExCredentials.Lookup

  @data %{"mail" => %{"enabled" => false, "address" => nil}, "region" => "local"}

  test "accepts atoms and strings without converting file data to atoms" do
    assert Lookup.fetch(@data, :region) == {:ok, "local"}
    assert Lookup.fetch(@data, "region") == {:ok, "local"}
    assert Lookup.fetch(@data, [:mail, "enabled"]) == {:ok, false}
  end

  test "distinguishes an explicit null from a missing key" do
    assert Lookup.fetch(@data, ["mail", :address]) == {:ok, nil}
    assert Lookup.fetch(@data, [:mail, :missing]) == :error
    assert Lookup.fetch(@data, :missing) == :error
  end

  test "an empty path or traversal past a leaf does not disclose the parent" do
    assert Lookup.fetch(@data, []) == :error
    assert Lookup.fetch(@data, [:region, :missing]) == :error
    assert Lookup.fetch(@data, [:mail, :address, :missing]) == :error
  end
end
