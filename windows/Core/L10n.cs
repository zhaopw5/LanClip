using System.Globalization;
using System.Reflection;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace LanClip.Core;

public sealed record LanguageInfo(string Code, string Name);

/// <summary>
/// Shared UI dictionary loader. Every visible string comes from locale/&lt;lang&gt;.json in the project root.
/// Adding a new language only requires adding locale/&lt;lang&gt;.json; the language picker discovers it automatically.
/// Lookup fallback: current language → zh → key.
/// </summary>
public static class L10n
{
    private const string FallbackLanguage = "zh";
    private static readonly Dictionary<string, Dictionary<string, string>> Dicts = new(StringComparer.OrdinalIgnoreCase);
    private static readonly List<LanguageInfo> LanguageList = new();
    private static string _current = FallbackLanguage;

    public static IReadOnlyList<LanguageInfo> Languages => LanguageList;
    public static string CurrentLanguage => _current;

    public static void Init(string? preferred)
    {
        Dicts.Clear();
        LanguageList.Clear();

        var assembly = typeof(L10n).Assembly;
        foreach (var resource in assembly.GetManifestResourceNames())
        {
            if (!resource.StartsWith("locale.", StringComparison.OrdinalIgnoreCase) ||
                !resource.EndsWith(".json", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            try
            {
                using var stream = assembly.GetManifestResourceStream(resource);
                if (stream is null) continue;
                var dict = JsonSerializer.Deserialize<Dictionary<string, string>>(stream);
                if (dict is null) continue;
                var code = dict.TryGetValue("_language_code", out var c) && !string.IsNullOrWhiteSpace(c)
                    ? c
                    : resource["locale.".Length..^".json".Length];
                var name = dict.TryGetValue("_language_name", out var n) && !string.IsNullOrWhiteSpace(n) ? n : code;
                Dicts[code] = dict;
                LanguageList.Add(new LanguageInfo(code, name));
            }
            catch (Exception ex)
            {
                Logs.App?.Warn($"locale resource {resource} skipped: {ex.GetType().Name}: {ex.Message}");
            }
        }

        if (!Dicts.ContainsKey(FallbackLanguage) && Dicts.Count > 0)
        {
            // Extremely defensive: fall back to the first available dictionary.
            var first = Dicts.Keys.First();
            Dicts[FallbackLanguage] = Dicts[first];
        }

        LanguageList.Sort((a, b) =>
        {
            if (a.Code.Equals(FallbackLanguage, StringComparison.OrdinalIgnoreCase)) return -1;
            if (b.Code.Equals(FallbackLanguage, StringComparison.OrdinalIgnoreCase)) return 1;
            return string.Compare(a.Name, b.Name, StringComparison.CurrentCulture);
        });

        SetLanguage(IsSupported(preferred) ? preferred! : FallbackLanguage);
    }

    public static bool IsSupported(string? code) => !string.IsNullOrWhiteSpace(code) && Dicts.ContainsKey(code);

    public static void SetLanguage(string code)
    {
        if (!IsSupported(code)) code = FallbackLanguage;
        if (!Dicts.ContainsKey(code)) return;
        _current = code;
        try
        {
            var culture = CultureInfo.GetCultureInfo(code.Equals("zh", StringComparison.OrdinalIgnoreCase) ? "zh-CN" : code);
            CultureInfo.CurrentCulture = culture;
            CultureInfo.CurrentUICulture = culture;
            CultureInfo.DefaultThreadCurrentCulture = culture;
            CultureInfo.DefaultThreadCurrentUICulture = culture;
        }
        catch
        {
            // Formatting falls back to the current system culture.
        }
    }

    public static string T(string key)
    {
        if (Dicts.TryGetValue(_current, out var current) && current.TryGetValue(key, out var value) && value is not null)
        {
            return value;
        }
        if (Dicts.TryGetValue(FallbackLanguage, out var fallback) && fallback.TryGetValue(key, out var zhValue) && zhValue is not null)
        {
            return zhValue;
        }
        return key;
    }

    public static string F(string key, params object?[] args)
    {
        var format = T(key);
        try
        {
            // The shared dictionaries use named placeholders like {name} / {count}; map them to positional args
            // in order of first appearance. (string.Format only supports numeric placeholders.)
            var names = new List<string>();
            foreach (Match match in PlaceholderRegex.Matches(format))
            {
                var name = match.Groups[1].Value;
                if (!names.Contains(name)) names.Add(name);
            }
            if (names.Count == 0) return format;
            return PlaceholderRegex.Replace(format, match =>
            {
                var index = names.IndexOf(match.Groups[1].Value);
                if (index < 0 || index >= args.Length) return match.Value;
                return Convert.ToString(args[index], CultureInfo.CurrentCulture) ?? "";
            });
        }
        catch
        {
            return format;
        }
    }

    private static readonly Regex PlaceholderRegex = new(@"\{([A-Za-z_][A-Za-z0-9_]*)\}", RegexOptions.Compiled | RegexOptions.CultureInvariant);
}
