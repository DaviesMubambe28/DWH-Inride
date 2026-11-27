import pathlib
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[2]


class DispatchRadiusContractTest(unittest.TestCase):
    def test_ui_has_no_literal_dispatch_radius_or_raw_placeholder(self):
        source = (ROOT / "core-ui/src/main/java/zm/co/dhwinride/core/ui/passenger/PassengerApp.kt").read_text()
        self.assertNotIn('Searching within 400 m', source)
        self.assertNotIn('{{distance}}', source)
        self.assertNotIn('undefined km', source)
        self.assertIn('"Searching within $it"', source)

    def test_database_is_the_single_dispatch_radius_source(self):
        migration = (ROOT / "supabase/migrations/20261126120000_nearby_dispatch_and_admin_removal.sql").read_text()
        repository = (ROOT / "core-ui/src/main/java/zm/co/dhwinride/core/data/SupabaseRepositories.kt").read_text()
        self.assertIn("dispatch_radius_meters integer not null default 400", migration)
        self.assertIn("settings.dispatch_radius_meters", migration)
        self.assertIn('rpc("pilot_dispatch_radius_meters")', repository)

    def test_rider_feed_has_safe_polling_fallback_when_realtime_cannot_read_full_trip_row(self):
        repository = (ROOT / "core-ui/src/main/java/zm/co/dhwinride/core/data/SupabaseRepositories.kt").read_text()
        self.assertIn("val pollingFallback = flow", repository)
        self.assertIn("delay(3_000)", repository)
        self.assertIn("merge(changes.map { Unit }, pollingFallback)", repository)


if __name__ == "__main__":
    unittest.main()
