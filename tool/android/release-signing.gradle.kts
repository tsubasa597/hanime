
// --- Release signing (appended by tool/prepare_platforms.sh) ---
// Signs release builds with the keystore at $HANIME_KEYSTORE, when set; CI sets
// it and the variables below from the repo's secrets. Without it, release
// builds keep the template's debug key, so local builds still work.
// (Read from the environment: `java.util` doesn't resolve in this script,
// where `java` names Gradle's java extension.)
val releaseKeystore: String? = System.getenv("HANIME_KEYSTORE")?.takeIf { it.isNotEmpty() }
if (releaseKeystore != null) {
    fun env(name: String): String =
        System.getenv(name)?.takeIf { it.isNotEmpty() } ?: throw GradleException("HANIME_KEYSTORE is set but $name is not")
    extensions.configure<com.android.build.api.dsl.ApplicationExtension> {
        val release = signingConfigs.create("release") {
            storeFile = file(releaseKeystore)
            storePassword = env("HANIME_KEYSTORE_PASSWORD")
            keyAlias = env("HANIME_KEY_ALIAS")
            keyPassword = env("HANIME_KEY_PASSWORD")
        }
        buildTypes.getByName("release").signingConfig = release
    }
}
