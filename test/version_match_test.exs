defmodule Zenohex.VersionMatchTest do
  use ExUnit.Case

  @readme "README.md"
  @cargo_toml "native/zenohex_nif/Cargo.toml"
  @cargo_lock "native/zenohex_nif/Cargo.lock"

  test "the README dependency example matches the project version on stable releases" do
    project_version = Keyword.fetch!(Mix.Project.config(), :version)
    requirement = version(@readme, ~r/^\s*\{:zenohex,\s*"([^"]+)"/m)

    assert String.starts_with?(requirement, "~> ")
    assert {:ok, _} = Version.parse_requirement(requirement)

    # Pre-releases may keep the README on the latest stable version.
    if Version.parse!(project_version).pre == [] do
      assert requirement == "~> #{project_version}"
    end
  end

  test "the Zenoh version used in release notes matches Cargo.toml and Cargo.lock" do
    announcement = ~r/^\*\*Currently, Zenohex uses version (\S+) of Zenoh\.\*\*\r?$/m
    zenoh = version(@readme, announcement)

    assert Toml.decode_file!(@cargo_toml)["dependencies"]["zenoh"]["version"] == "=#{zenoh}"
    assert zenoh in locked_versions("zenoh")
  end

  describe "Elixir/Erlang" do
    for filename <- ["code-analysis.yml", "release-automation.yml"] do
      test "#{filename} version match" do
        workflow = ".github/workflows/" <> unquote(filename)
        tools = tool_versions()

        assert version(workflow, ~r/^\s*OTP_VERSION:\s*(\S+)/m) == tools.erlang
        assert version(workflow, ~r/^\s*ELIXIR_VERSION:\s*(\S+)/m) == tools.elixir
      end
    end

    test "test.yml includes the Erlang/Elixir pair from .tool-versions" do
      tools = tool_versions()
      pair = ~r/^\s*-\s+otp_version:\s*(\S+)\s+elixir_version:\s*(\S+)/m
      pairs = Regex.scan(pair, File.read!(".github/workflows/test.yml"), capture: :all_but_first)

      assert [tools.erlang, tools.elixir] in pairs
    end

    test "the README and .tool-versions use the Elixir build for the configured OTP" do
      tools = tool_versions()
      [otp_major | _] = String.split(tools.erlang, ".")

      assert tools.otp == otp_major
      assert version(@readme, ~r/^- Erlang\/OTP (\S+)/m) == tools.erlang
      assert version(@readme, ~r/^- Elixir (\S+)/m) == "#{tools.elixir}-otp-#{otp_major}"
    end
  end

  describe "Rust" do
    test "package version match" do
      project_version = Keyword.fetch!(Mix.Project.config(), :version)

      assert Toml.decode_file!(@cargo_toml)["package"]["version"] == project_version
      assert locked_versions("zenohex_nif") == [project_version]
    end

    test "rust version match" do
      rust = Toml.decode_file!("native/zenohex_nif/rust-toolchain.toml")["toolchain"]["channel"]
      action = ~r/^\s*uses:\s*dtolnay\/rust-toolchain@(\S+)/m

      assert version(".github/workflows/nif_precompile.yml", action) == rust
      assert version(@readme, ~r/^- Rust (\S+)/m) == rust
    end
  end

  defp tool_versions do
    erlang = version(".tool-versions", ~r/^erlang\s+(\S+)/m)
    build = version(".tool-versions", ~r/^elixir\s+(\S+)/m)
    [elixir, otp] = String.split(build, "-otp-")
    %{erlang: erlang, elixir: elixir, otp: otp}
  end

  defp locked_versions(name) do
    packages = Toml.decode_file!(@cargo_lock)["package"]
    for %{"name" => ^name, "version" => version} <- packages, do: version
  end

  defp version(path, pattern) do
    matches = Regex.scan(pattern, File.read!(path), capture: :all_but_first)

    case Enum.uniq(matches) do
      [[value]] -> value
      [] -> flunk("No version matching #{inspect(pattern)} in #{path}")
      values -> flunk("Conflicting versions in #{path} (#{inspect(values)})")
    end
  end
end
