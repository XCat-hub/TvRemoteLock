# Keep Gson reflection / TypeToken signatures
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod
-keepattributes InnerClasses

# Keep TvRemoteLock data models used with Gson
-keep class com.tvremotelock.tv.engine.** { *; }
-keep class com.tvremotelock.tv.command.** { *; }
-keep class com.tvremotelock.tv.relay.** { *; }

# NanoHTTPD
-keep class fi.iki.elonen.** { *; }
-dontwarn fi.iki.elonen.**

# OkHttp / Okio
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
-keepnames class okhttp3.internal.publicsuffix.PublicSuffixDatabase
