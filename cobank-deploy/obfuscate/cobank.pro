# ProGuard rules for the coBank Spring Boot jar (obfuscate-jar.ps1 adds -injars/-outjars/-libraryjars).
#
# Goal: make decompiled coBank code hard to follow WITHOUT breaking Spring, Hibernate or Jackson,
# which find things by name at runtime. So:
#   - class names are kept (Spring bean names, component scan, Hibernate entity names, logs);
#   - public/protected members are kept (controllers, services behind proxies, repositories whose
#     method names ARE the query, getters/setters Jackson and MapStruct use);
#   - anything carrying a framework annotation is kept (@Autowired fields, @Bean methods, ...);
#   - entities, DTOs, enums and records are kept whole (field names are the DB / JSON schema);
#   - everything else is renamed: private and package-private methods and fields get short
#     meaningless names, local variable names are dropped, source file names are hidden.
# Line numbers stay so a stack trace can be decoded with mapping.txt (kept by the vendor only).

# Spring's classpath scanning looks packages up as directory entries inside the jars.
-keepdirectories

-dontshrink
-dontoptimize
-dontusemixedcaseclassnames
-ignorewarnings
-dontnote
-dontwarn

-keepattributes Signature,InnerClasses,EnclosingMethod,Exceptions,MethodParameters,Record,PermittedSubclasses,NestHost,NestMembers,AnnotationDefault,RuntimeVisibleAnnotations,RuntimeVisibleParameterAnnotations,RuntimeVisibleTypeAnnotations,RuntimeInvisibleAnnotations,LineNumberTable,SourceFile
-renamesourcefileattribute SourceFile

# Every coBank class keeps its name and its public/protected API.
-keep class com.eaglex.** {
    public protected <fields>;
    public protected <methods>;
}
-keep interface com.eaglex.** { *; }

# Members the frameworks reach by reflection (any visibility).
-keepclassmembers class com.eaglex.** {
    @org.springframework.** *;
    @jakarta.** *;
    @javax.** *;
    @com.fasterxml.** *;
    @io.swagger.** *;
    @org.hibernate.** *;
    @org.mapstruct.** *;
    <init>(...);
}

# Data model: field names are database columns, JSON properties and Spring Data query paths.
-keep class com.eaglex.**.entity.** { *; }
-keep class com.eaglex.**.dto.** { *; }
-keep class com.eaglex.**.response.** { *; }
-keep class com.eaglex.**.request.** { *; }
-keep class com.eaglex.**.enums.** { *; }
-keep @jakarta.persistence.Entity class * { *; }
-keep @jakarta.persistence.Embeddable class * { *; }
-keep @jakarta.persistence.MappedSuperclass class * { *; }
-keep class com.eaglex.** extends java.lang.Record { *; }
-keep class com.eaglex.** extends java.lang.Enum { *; }
-keep class com.eaglex.** extends java.lang.Throwable { *; }

-keepclassmembers class com.eaglex.** implements java.io.Serializable {
    static final long serialVersionUID;
    private void writeObject(java.io.ObjectOutputStream);
    private void readObject(java.io.ObjectInputStream);
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}

# Entry point.
-keepclasseswithmembers class com.eaglex.** {
    public static void main(java.lang.String[]);
}
