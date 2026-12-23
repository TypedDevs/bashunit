#!/usr/bin/env bash

# Every character of ASCII that a text can have. Spelled out, because a range such as a-z
# also has an ñ in some languages. "]" has to be the first and "-" the last one.
_BASHUNIT_REPORTS_ASCII=$']\t\n\r\033 !"#$%&\'()*+,./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\\\^_`'
_BASHUNIT_REPORTS_ASCII="${_BASHUNIT_REPORTS_ASCII}abcdefghijklmnopqrstuvwxyz{|}~-"

_BASHUNIT_REPORTS_VALID_TEXT_OUT=""

# Writes a text into the slot with a "�" for each byte that is not UTF-8. A test can print
# any byte, and a single one makes a JUnit or JSON report unreadable.
# Arguments: $1 - the text
function bashunit::reports::valid_text_to_slot() {
  _BASHUNIT_REPORTS_VALID_TEXT_OUT=$1
  case "$1" in
  *[!$_BASHUNIT_REPORTS_ASCII]*) ;;
  *) return 0 ;;
  esac
  # The mark keeps line ends that are the last characters.
  _BASHUNIT_REPORTS_VALID_TEXT_OUT=$(printf '%s_\n' "$1" | bashunit::dependencies::run env LC_ALL=C awk -v BINMODE=3 '
    BEGIN {
      next_byte = "[\200-\277]"
      letters = "[\001-\177]|[\302-\337]" next_byte
      letters = letters "|\340[\240-\277]" next_byte "|[\341-\354\356]" next_byte next_byte
      # Without halves of a pair and the two characters that XML refuses.
      letters = letters "|\355[\200-\237]" next_byte
      letters = letters "|\357[\200-\276]" next_byte "|\357\277[\200-\275]"
      letters = letters "|\360[\220-\277]" next_byte next_byte
      letters = letters "|[\361-\363]" next_byte next_byte next_byte
      letters = letters "|\364[\200-\217]" next_byte next_byte
      valid = "^(" letters ")+"
    }
    {
      # In pieces, because a line can be long and have many such bytes.
      size = length($0)
      for (start = 1; start <= size; start += RLENGTH) {
        piece = substr($0, start, 1000)
        if (match(piece, valid)) {
          printf "%s", substr(piece, 1, RLENGTH)
        } else {
          printf "\357\277\275"
          RLENGTH = 1
        }
      }
      print ""
    }
  ')
  _BASHUNIT_REPORTS_VALID_TEXT_OUT=${_BASHUNIT_REPORTS_VALID_TEXT_OUT%_}
}
