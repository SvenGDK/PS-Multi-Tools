# Everybody can read the source code, so its names stay. The log files that users send are readable without a list of changed names.
-dontobfuscate
-keepattributes SourceFile,LineNumberTable

# Commons Compress knows formats whose libraries are not part of the app, because no tool needs them.
-dontwarn com.github.luben.zstd.**
-dontwarn org.brotli.dec.**
-dontwarn org.objectweb.asm.**
