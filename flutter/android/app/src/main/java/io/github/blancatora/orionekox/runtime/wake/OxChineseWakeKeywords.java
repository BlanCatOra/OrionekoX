package io.github.blancatora.orionekox.runtime.wake;

import android.annotation.TargetApi;
import android.icu.text.Transliterator;
import android.os.Build;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.Reader;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.Function;

/** 生成 Sherpa ppinyin 词条。返回拼音供使用者核对昵称的读音。 */
public final class OxChineseWakeKeywords {
    private static final String[] INITIALS = {
        "zh", "ch", "sh", "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h",
        "j", "q", "x", "r", "z", "c", "s", "y", "w",
    };

    private final Set<String> vocabulary = new HashSet<>();

    public OxChineseWakeKeywords(Reader tokens) throws IOException {
        BufferedReader reader = new BufferedReader(tokens);
        Set<Integer> ids = new HashSet<>();
        String line;
        while ((line = reader.readLine()) != null) {
            String[] columns = line.trim().split("\\s+");
            if (columns.length != 2) throw new IOException("Invalid tokens.txt row");
            int id;
            try {
                id = Integer.parseInt(columns[1]);
            } catch (NumberFormatException error) {
                throw new IOException("Invalid token ID", error);
            }
            if (id < 0 || !ids.add(id) || !vocabulary.add(columns[0])) {
                throw new IOException("Duplicate or invalid token");
            }
        }
        if (vocabulary.isEmpty()) throw new IOException("Empty token table");
    }

    public static final class Entry {
        public final String name;
        public final List<String> pinyin;
        private final List<String> tokens;

        private Entry(String name, List<String> pinyin, List<String> tokens) {
            this.name = name;
            this.pinyin = Collections.unmodifiableList(new ArrayList<>(pinyin));
            this.tokens = Collections.unmodifiableList(new ArrayList<>(tokens));
        }

        public String keywordLine() {
            return String.join(" ", tokens) + " @" + name;
        }
    }

    public static final class UnsupportedReading extends IllegalArgumentException {
        public final String code;

        private UnsupportedReading(String code, String message) {
            super(message);
            this.code = code;
        }
    }

    public Entry fromAndroid(String text) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            throw new UnsupportedReading("transliteratorUnavailable", "Enter the tone-marked pinyin.");
        }
        return fromPlainText(text, AndroidPinyin.create());
    }

    public Entry fromPlainText(String text, Function<String, String> transliterate) {
        String name = name(text);
        int count = name.codePointCount(0, name.length());
        List<String> reading = syllables(transliterate.apply(name));
        if (reading.size() == count) return build(name, reading);

        List<String> individual = new ArrayList<>(count);
        for (int index = 0; index < name.length();) {
            int point = name.codePointAt(index);
            index += Character.charCount(point);
            List<String> one = syllables(transliterate.apply(new String(Character.toChars(point))));
            if (one.size() != 1) throw new UnsupportedReading("readingRequired", "A Han character needs a reading.");
            individual.add(one.get(0));
        }
        return build(name, individual);
    }

    public Entry fromPinyin(String text, String reading) {
        String name = name(text);
        return build(name, syllables(reading));
    }

    private Entry build(String name, List<String> pinyin) {
        if (pinyin.size() != name.codePointCount(0, name.length())) {
            throw new UnsupportedReading("readingRequired", "Provide one pinyin syllable for each Han character.");
        }
        List<String> tokens = new ArrayList<>();
        for (String syllable : pinyin) {
            if (!syllable.codePoints().allMatch(c -> Character.isLetter(c) &&
                Character.UnicodeScript.of(c) == Character.UnicodeScript.LATIN)) {
                throw new UnsupportedReading("readingRequired", "Provide tone-marked pinyin.");
            }
            String initial = "";
            for (String candidate : INITIALS) {
                if (syllable.startsWith(candidate)) {
                    initial = candidate;
                    break;
                }
            }
            if (!initial.isEmpty()) addToken(tokens, initial);
            String ending = syllable.substring(initial.length());
            if (!ending.isEmpty()) addToken(tokens, ending);
        }
        return new Entry(name, pinyin, tokens);
    }

    private void addToken(List<String> tokens, String token) {
        if (!vocabulary.contains(token)) {
            throw new UnsupportedReading("tokenUnavailable", "Model token is absent: " + token);
        }
        tokens.add(token);
    }

    private static String name(String input) {
        String value = Normalizer.normalize(input.trim(), Normalizer.Form.NFC);
        if (value.isEmpty() || !value.codePoints().allMatch(c -> Character.isIdeographic(c) &&
            Character.UnicodeScript.of(c) == Character.UnicodeScript.HAN)) {
            throw new UnsupportedReading("invalidName", "Provide a name written in Han characters.");
        }
        return value;
    }

    private static List<String> syllables(String reading) {
        String value = Normalizer.normalize(reading.trim(), Normalizer.Form.NFC).toLowerCase(Locale.ROOT);
        return value.isEmpty() ? Collections.emptyList() : Arrays.asList(value.split("\\s+"));
    }

    @TargetApi(29)
    private static final class AndroidPinyin {
        static Function<String, String> create() {
            try {
                Transliterator tool = Transliterator.getInstance("Han-Latin");
                return tool::transliterate;
            } catch (IllegalArgumentException error) {
                throw new UnsupportedReading("transliteratorUnavailable", "Enter the tone-marked pinyin.");
            }
        }
    }
}
