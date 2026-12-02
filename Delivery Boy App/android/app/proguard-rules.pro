# Release builds are shrunk by R8. Google Mobile Ads pulls in WorkManager, whose
# Room database is created by reflection (Class.forName("..._Impl")). Without
# these rules R8 strips WorkDatabase_Impl and the app crashes at launch with
# "Failed to create an instance of androidx.work.impl.WorkDatabase".
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
