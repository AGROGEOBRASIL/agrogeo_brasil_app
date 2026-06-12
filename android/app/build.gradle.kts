import java.util.Properties
import java.io.FileInputStream
import org.gradle.api.GradleException
import java.io.File

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

fun getKeystoreProperty(properties: Properties, key: String, propertyFilePath: String): String {
    val value = properties.getProperty(key)
    if (value.isNullOrBlank()) {
        throw GradleException("Propriedade '$key' ausente ou vazia no arquivo $propertyFilePath. Verifique se está configurada corretamente.")
    }
    return value
}

val keystoreProperties = Properties()
val keystorePropertiesFile = project.file("key.properties")

if (keystorePropertiesFile.exists()) {
    try {
        FileInputStream(keystorePropertiesFile).use { fis ->
            keystoreProperties.load(fis)
        }
    } catch (e: Exception) {
        throw GradleException("Falha ao carregar o arquivo key.properties de ${keystorePropertiesFile.absolutePath}. Erro: ${e.message}")
    }
} else {
    println("AVISO: Arquivo key.properties não encontrado em ${keystorePropertiesFile.absolutePath}. A configuração de assinatura para 'release' falhará se este arquivo for necessário.")
}

android {
    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists() && !keystoreProperties.isEmpty) {
                try {
                    keyAlias = getKeystoreProperty(keystoreProperties, "keyAlias", keystorePropertiesFile.name)
                    storePassword = getKeystoreProperty(keystoreProperties, "storePassword", keystorePropertiesFile.name)
                    val storeFileValue = getKeystoreProperty(keystoreProperties, "storeFile", keystorePropertiesFile.name)
                    keyPassword = getKeystoreProperty(keystoreProperties, "keyPassword", keystorePropertiesFile.name)

                    val resolvedStoreFile: File = project.file(storeFileValue)
                    this.storeFile = resolvedStoreFile

                    if (!resolvedStoreFile.exists()) {
                        throw GradleException("Arquivo Keystore (storeFile) não encontrado. Caminho especificado em key.properties (storeFile='$storeFileValue') resolvido para '${resolvedStoreFile.absolutePath}'. Verifique se o caminho está correto e o arquivo existe.")
                    }
                } catch (e: GradleException) {
                    println("ERRO CRÍTICO: Falha ao configurar a assinatura para o build 'release': ${e.message}")
                    println("Verifique o arquivo '${keystorePropertiesFile.absolutePath}' e o caminho para o arquivo keystore.")
                    throw e
                }
            } else {
                val isCiEnvironment = System.getenv("CI") != null
                if (!isCiEnvironment) {
                    val errorMessage = if (!keystorePropertiesFile.exists()) {
                        "Arquivo key.properties não encontrado em ${keystorePropertiesFile.absolutePath}."
                    } else {
                        "Arquivo key.properties (${keystorePropertiesFile.absolutePath}) está vazio."
                    }
                    throw GradleException("$errorMessage Não é possível configurar a assinatura de release.")
                } else {
                    println("AVISO: key.properties não encontrado ou vazio em ambiente CI. Assumindo que a assinatura será gerenciada externamente.")
                }
            }
        }
    }

    namespace = "br.com.agrogeo.agrogeo_brasil_app"
    compileSdk = 36
    ndkVersion = "27.0.12077973"

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "br.com.agrogeo.agrogeo_brasil_app"
        multiDexEnabled = true
        minSdk = flutter.minSdkVersion
        targetSdk = 35

        // ✅ Versão atualizada
        versionCode = 16
        versionName = "1.0.5"

        // ✅ Suporte a 16 KB memory page sizes
        ndk {
            // Arquiteturas principais (arm64-v8a é essencial para 16KB)
            abiFilters.addAll(listOf("armeabi-v7a", "arm64-v8a", "x86_64"))
        }
    }

    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }
        }
    }

    // ✅ Packaging options para 16 KB
    packaging {
        jniLibs {
            useLegacyPackaging = false
        }
    }

    lint {
        disable += "Instantiatable"
        checkReleaseBuilds = false
        abortOnError = false
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.6.2")
}

flutter {
    source = "../.."
}