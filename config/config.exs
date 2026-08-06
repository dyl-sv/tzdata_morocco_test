import Config

# The change under test only exists in IANA 2026c or later, and :tzdata 1.1.4
# ships a prebuilt snapshot of 2026b inside the hex package. So the database has
# to come from somewhere else. See README.md for the trade-off between these.

if System.get_env("TZDATA_PINNED") == "1" do
  config :tzdata, :autoupdate, :disabled
  config :tzdata, :data_dir, Path.expand("../priv/tzdata", __DIR__)
else
  # Asynchronous: for the first ~4s of a run the loaded release is still the
  # bundled 2026b, which TzdataMoroccoTest.await_release!/1 waits out.
  config :tzdata, :autoupdate, :enabled
end
