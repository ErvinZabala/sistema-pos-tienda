# Reglas para la versión final (R8).
# El lector de texto de ML Kit menciona idiomas que NO usamos (solo latino).
# Sin estas líneas la compilación final falla por "clases faltantes".
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
