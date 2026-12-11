# Flutter rules
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }

# SharedPreferences Pigeon bindings and registrars
-keep class io.flutter.plugins.sharedpreferences.** { *; }
-keep class io.flutter.plugins.sharedpreferences.SharedPreferencesApiRegistrar { *; }
-keep class io.flutter.plugins.sharedpreferences.SharedPreferencesAsyncApiRegistrar { *; }

# Image Picker
-keep class io.flutter.plugins.imagepicker.** { *; }

# Kotlin Coroutines
-keepnames class kotlinx.coroutines.** { *; }

# Suppress Play Core split warnings when not using deferred components
-dontwarn com.google.android.play.core.**
