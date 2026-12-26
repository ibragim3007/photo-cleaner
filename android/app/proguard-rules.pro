# Readable crash reports.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# An annotation the Play review library mentions and doesn't ship.
-dontwarn com.google.android.gms.common.annotation.NoNullnessRewrite
