#!/usr/bin/env bash
# reviewer と risk から model と effort を決める唯一の定義。model 名はこのファイル以外に書かない。
# source して使い、REVIEW_DEFAULT_MODEL と REVIEW_DEFAULT_EFFORT を設定する。未知の組み合わせは 1 を返す。
review_model_for() {
  case "$1/$2" in
    codex/medium) REVIEW_DEFAULT_MODEL=gpt-6.2-sol REVIEW_DEFAULT_EFFORT=medium ;;
    codex/high) REVIEW_DEFAULT_MODEL=gpt-6.3-astra REVIEW_DEFAULT_EFFORT=medium ;;
    claude/medium) REVIEW_DEFAULT_MODEL=sonnet REVIEW_DEFAULT_EFFORT=high ;;
    claude/high) REVIEW_DEFAULT_MODEL=opus REVIEW_DEFAULT_EFFORT=high ;;
    *) return 1 ;;
  esac
}
