# The text recognition plugin refers to the Chinese, Devanagari, Japanese and
# Korean recognisers, which this app does not ship (Latin script only: plates,
# chassis numbers, odometers). Without these lines the release build stops.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
