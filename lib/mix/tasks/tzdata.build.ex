defmodule Mix.Tasks.Tzdata.Build do
  @shortdoc "Builds the pinned IANA release into the project's :tzdata data dir"

  @moduledoc """
  Builds `priv/tzdata/release_ets/<release>.v2.ets` from the IANA tarball
  vendored in `priv/iana`, so that the tz database under test is pinned by this
  repository instead of by the `:tzdata` hex package.

      mix tzdata.build

  `Tzdata.DataBuilder.load_and_save_table/0` would do exactly this, but it
  hardcodes the "latest" download URL and so cannot be pointed at a specific
  release. The steps below mirror it against a local tarball instead. That
  couples this task to `:tzdata` internals (all `@moduledoc false`); the release
  assertion in `test/test_helper.exs` is what catches it if they drift.

  To pin a different release, drop `tzdata<version>.tar.gz` into `priv/iana` and
  update `@release` / `@sha256`, from https://data.iana.org/time-zones/releases/.
  """

  use Mix.Task

  @release "2026c"
  @sha256 "e4a178a4477f3d0ea77cc31828ff72aa38feff8d61aa13e7e99e142e9d902be4"

  @impl Mix.Task
  def run(_args) do
    # app.config rather than app.start: starting :tzdata would seed the data dir
    # with the hex package's bundled release before we have written ours.
    Mix.Task.run("app.config")

    tarball = Path.join([File.cwd!(), "priv", "iana", "tzdata#{@release}.tar.gz"])
    verify_checksum!(tarball)

    ets_file = Path.join(release_dir(), "#{@release}.v#{Tzdata.EtsHolder.file_version()}.ets")

    if File.exists?(ets_file) do
      Mix.shell().info("tzdata #{@release} already built at #{relative(ets_file)}")
    else
      build!(tarball, ets_file)
      Mix.shell().info("Built tzdata #{@release} -> #{relative(ets_file)}")
    end

    prune_other_releases!(ets_file)
  end

  defp build!(tarball, ets_file) do
    tmp_dir = Path.join(release_dir(), "tmp_build_#{@release}")
    File.rm_rf!(tmp_dir)
    File.mkdir_p!(tmp_dir)

    try do
      :ok = :erl_tar.extract(String.to_charlist(tarball), [:compressed, {:cwd, tmp_dir}])

      extracted = tmp_dir |> Path.join("version") |> File.read!() |> String.trim()

      if extracted != @release do
        Mix.raise("#{relative(tarball)} contains release #{extracted}, expected #{@release}")
      end

      write_ets!(tmp_dir, ets_file)
    after
      File.rm_rf!(tmp_dir)
    end
  end

  # Mirrors Tzdata.DataBuilder.do_load_and_save_table/4.
  defp write_ets!(tzdata_dir, ets_file) do
    table = :ets.new(String.to_atom("tzdata_rel_#{@release}"), [:bag, :named_table])

    try do
      {:ok, map} = Tzdata.BasicDataMap.from_files_in_dir(tzdata_dir)

      :ets.insert(table, {:release_version, @release})
      :ets.insert(table, {:archive_content_length, 0})
      :ets.insert(table, {:rules, map.rules})
      :ets.insert(table, {:zones, map.zones})
      :ets.insert(table, {:links, map.links})
      :ets.insert(table, {:zone_list, map.zone_list})
      :ets.insert(table, {:link_list, map.link_list})
      :ets.insert(table, {:zone_and_link_list, map.zone_and_link_list})
      :ets.insert(table, {:by_group, map.by_group})
      # Trailing slash required: LeapSecParser concatenates the filename onto the
      # dir without a separator.
      :ets.insert(table, {:leap_sec_data, Tzdata.LeapSecParser.read_file(tzdata_dir <> "/")})

      Enum.each(map.zone_list, fn zone_name ->
        key = String.to_atom(zone_name)

        map
        |> Tzdata.PeriodBuilder.calc_periods(zone_name)
        |> Enum.each(fn p ->
          :ets.insert(table, {
            key,
            p.from.utc,
            p.from.wall,
            p.from.standard,
            p.until.utc,
            p.until.wall,
            p.until.standard,
            p.utc_off,
            p.std_off,
            p.zone_abbr
          })
        end)
      end)

      File.mkdir_p!(release_dir())
      # Write to .tmp first: :tzdata treats any matching .ets in this dir as a
      # complete release, so a half-written file would be picked up on boot.
      tmp_file = Path.join(release_dir(), "#{@release}.tmp")
      :ok = :ets.tab2file(table, String.to_charlist(tmp_file))
      :ok = :file.rename(tmp_file, ets_file)
    after
      :ets.delete(table)
    end
  end

  # :tzdata loads the lexicographically newest release it finds, so leaving others
  # in place would let a future one silently outrank the pin.
  defp prune_other_releases!(keep) do
    release_dir()
    |> File.ls!()
    |> Enum.filter(&Regex.match?(~r/^2\d{3}[a-z]\.v\d+\.ets$/, &1))
    |> Enum.map(&Path.join(release_dir(), &1))
    |> Enum.reject(&(&1 == keep))
    |> Enum.each(fn stale ->
      File.rm!(stale)
      Mix.shell().info("Removed unpinned release #{relative(stale)}")
    end)
  end

  defp verify_checksum!(tarball) do
    unless File.exists?(tarball) do
      Mix.raise("""
      Missing #{relative(tarball)}.

      Fetch it with:
          curl -o #{relative(tarball)} https://data.iana.org/time-zones/releases/tzdata#{@release}.tar.gz
      """)
    end

    actual = :sha256 |> :crypto.hash(File.read!(tarball)) |> Base.encode16(case: :lower)

    if actual != @sha256 do
      Mix.raise(
        "Checksum mismatch for #{relative(tarball)}\n  expected #{@sha256}\n  actual   #{actual}"
      )
    end
  end

  # Not Tzdata.Util.data_dir(): that only points here when TZDATA_PINNED=1 is
  # set, and this must write to the pinned dir either way. Kept in step with
  # config/config.exs.
  defp release_dir, do: Path.join([File.cwd!(), "priv", "tzdata", "release_ets"])

  defp relative(path), do: Path.relative_to(path, File.cwd!())
end
