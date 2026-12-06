pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    // AGP 8.13：兼容 flutter_inappwebview 6.x 等既有插件（AGP 9 移除了
    // proguard-android.txt 兼容层导致插件配置失败）；Gradle wrapper 取 Flutter 3.47
    // 最低要求 8.14.2。需使用 JDK 17（由环境 JAVA_HOME 或用户级 ~/.gradle/gradle.properties 提供）。
    id("com.android.application") version "8.13.0" apply false
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

include(":app")
