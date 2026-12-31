# Finds the texts of the scripts in this folder in the language of the system. The scripts read this file, it does nothing on its own.
# The translations in Texts.tsv come from the folder Translations of the repository, see Docs/Translations.md.

CODE=""
LOCALE=${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}
case "$LOCALE" in
  C | C.* | POSIX) ;;
  *.UTF-8* | *.utf-8* | *.UTF8* | *.utf8*)
    # LANGUAGE is a list and comes first, for example "de:en".
    case "${LANGUAGE:-}" in ?*) LOCALE=${LANGUAGE%%:*} ;; esac
    case "$LOCALE" in
      es | es.* | es_ES*) CODE=es ;;
      es_*) CODE=es-419 ;;
      pt | pt.* | pt_BR*) CODE=pt-BR ;;
      pt_*) CODE=pt-PT ;;
      zh_TW* | zh_HK* | zh_MO* | zh_Hant*) CODE=zh-Hant ;;
      zh*) CODE=zh-Hans ;;
      *) CODE=${LOCALE%%[_.@]*} ;;
    esac
    ;;
esac
# The text console of Linux has no letters for these languages.
case "${TERM:-}:$CODE" in linux:ar | linux:fa | linux:ja | linux:ko | linux:zh-*) CODE="" ;; esac

TEXTS="$(dirname "$0")/Texts.tsv"
own() {
  found=""
  if [ -n "$CODE" ] && [ -f "$TEXTS" ]; then
    found=$(awk -F '\t' -v code="$CODE" -v text="$1" '$1 == code && $2 == text { print $3; exit }' "$TEXTS")
  fi
  printf '%s' "${found:-$1}"
}
