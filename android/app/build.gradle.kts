import java.io.StringReader
import java.security.KeyStore
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 可选正式签名：`android/key.properties` 存在、四项齐全且 keystore 能成功加载时用正式签名；
// 否则回退 Flutter 的 debug 签名（本地自测 / CI 未配 Secrets 均不报错）。
// CI 的签名文件只在 tag 发布时由 Secrets 写入（见 .github/workflows/release.yml）。
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) {
        // Java Properties.load 不识别 UTF-8 BOM，先按文本读入并剥掉 BOM
        val text = f.readText(Charsets.UTF_8).removePrefix("\uFEFF")
        load(StringReader(text))
    }
}

val releaseKeystoreOk: Boolean = try {
    val storePath = keyProps.getProperty("storeFile")
    val storePwd = keyProps.getProperty("storePassword")
    val alias = keyProps.getProperty("keyAlias")
    val keyPwd = keyProps.getProperty("keyPassword")
    val ksFile = storePath?.let { file(it) }
    if (ksFile != null && ksFile.exists() &&
        !storePwd.isNullOrEmpty() && !alias.isNullOrEmpty() && !keyPwd.isNullOrEmpty()
    ) {
        // 预先加载 keystore 校验密码，避免问题拖到打包阶段才报错
        KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            ksFile.inputStream().use { load(it, storePwd.toCharArray()) }
        }
        true
    } else {
        false
    }
} catch (e: Exception) {
    println("签名配置无效（${e.message}），回退 debug 签名")
    false
}

android {
    namespace = "com.cxlab.study_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.cxlab.study_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseKeystoreOk) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
                enableV1Signing = true
                enableV2Signing = true
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (releaseKeystoreOk) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
