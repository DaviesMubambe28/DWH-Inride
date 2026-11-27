import pathlib
import unittest


ROOT = pathlib.Path(__file__).resolve().parents[2]


class AndroidMapContractTest(unittest.TestCase):
    def test_both_apps_have_internet_and_runtime_mapbox_token_gate(self):
        for app in ("passenger-app", "rider-app"):
            manifest = (ROOT / app / "src/main/AndroidManifest.xml").read_text()
            activity = next((ROOT / app / "src/main/java").rglob("MainActivity.kt")).read_text()
            gradle = (ROOT / app / "build.gradle.kts").read_text()
            self.assertIn('android.permission.INTERNET', manifest)
            self.assertIn('BuildConfig.MAPBOX_PUBLIC_TOKEN.startsWith("pk.")', activity)
            self.assertIn('buildConfigField("String", "MAPBOX_PUBLIC_TOKEN"', gradle)

    def test_map_has_style_camera_height_renderer_and_complete_lifecycle(self):
        source = (ROOT / "core-ui/src/main/java/zm/co/dhwinride/core/ui/Components.kt").read_text()
        for contract in (
            "textureView = false",
            "loadStyleUri(DEFAULT_MAPBOX_STYLE)",
            "CameraOptions.Builder()",
            "AndroidView(modifier = Modifier.fillMaxSize()",
            "override fun onStart",
            "override fun onResume",
            "override fun onStop",
            "override fun onDestroy",
        ):
            self.assertIn(contract, source)
        self.assertIn("LaunchedEffect(markers, styleLoaded)", source)

    def test_release_shrinker_keeps_mapbox_runtime(self):
        rules = (ROOT / "core-ui/proguard-rules.pro").read_text()
        self.assertIn("-keep class com.mapbox.** { *; }", rules)


if __name__ == "__main__":
    unittest.main()
