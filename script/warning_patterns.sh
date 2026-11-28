# shellcheck shell=bash
# The definition of a warning, shared by the CI warning gate (script/warning_gate.sh) and
# script/check: any line saying warning or deprecation, in any of the forms tools print them.
#
# Usage: warning_lines < log   (prints every warning line of the log with its line number)
warning_lines() {
  local pattern
  pattern='[Ww]arning:|WARNING:|\bWARN\b|::warning|##\[warning\]'
  pattern+='|DEPRECATION|DEPRECATED|is deprecated|will be deprecated|Node\.js [0-9]+ actions are deprecated'
  # Upstream output that matches but is no warning about this repository, each line matched in
  # full; the same words anywhere else still fail:
  # - CodeQL prints the JSON schema of its extractor options, whose "title" and "description"
  #   fields document a deprecated option ("DEPRECATED - Whether to use buildless ...");
  # - the Harden-Runner agent, whose post step prints its log: on Linux, dpkg's notice when the
  #   agent uninstalls Docker (disable-sudo-and-containers) from the runner image; on Windows,
  #   its process monitor noting a reused process ID, or that it handled a process event more
  #   than 3 seconds after the event (the monitor lagging behind a busy runner).
  local timestamp='^[0-9]+:[0-9TZ:.-]+ +'
  local codeql_schema="${timestamp}\"(title|description)\" : \""
  local dpkg_notice="${timestamp}[A-Z][a-z]{2}, [0-9]{2} [A-Z][a-z]{2} [0-9]{4} [0-9:]{8} GMT:dpkg: warning: "
  dpkg_notice+="while removing docker-ce, directory '(/usr/libexec|/etc)/docker' not empty so not removed[[:space:]]*$"
  local reused_pid="${timestamp}time=[0-9TZ:.-]+ level=WARN "
  reused_pid+='msg="(pid reused|existing process not stopped, resetting it)" '
  reused_pid+='pid=[0-9]+ exe=[^ ]+ existingExe=[^ ]+ existingStartTime=[0-9TZ:.-]+[[:space:]]*$'
  local late_event="${timestamp}time=[0-9TZ:.-]+ level=WARN "
  late_event+='msg="Process event is older than 3 seconds" '
  late_event+='pid=[0-9]+#[0-9]+ diff=[0-9.hms]+ timestamp=[0-9TZ:.-]+[[:space:]]*$'
  local upstream=("${codeql_schema}" "${dpkg_notice}" "${reused_pid}" "${late_event}")
  local exceptions
  exceptions=$(IFS='|' && printf '%s' "${upstream[*]}")
  grep -nE -e "${pattern}" | grep -vE -e "${exceptions}" || true
}
