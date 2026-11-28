# Copyright (c) 2026 Vitalii Lazebnyi
# typed: strong
# frozen_string_literal: true

module SimpleCov
  module Formatter
    class AIFormatter
      class MarkdownBuilder
        # Enforces the configured size ceiling on the report. Every section appends through
        # {#admit}, which only writes a fragment when it still fits below the ceiling minus the
        # room reserved for the closing truncation notice, so the finished file never exceeds
        # `max_file_size_kb`. Fragments are admitted whole: one that does not fit is dropped and
        # reported back to the caller, which then writes as much of it as {#remaining_bytes}
        # allows and closes its section. The notice itself is written through {#write_notice}
        # once every section has reported what it left out.
        class ReportBudget
          extend T::Sig

          # The number of bytes in a kilobyte (metric kB, matching the "kB" unit shown to users)
          BYTES_PER_KB = 1000
          private_constant(:BYTES_PER_KB)
          # Alert heading for truncated reports
          TRUNCATION_ALERT_HEADING = "> **[WARNING] TRUNCATION NOTIFICATION:**\n"
          public_constant(:TRUNCATION_ALERT_HEADING)
          # Alert body for truncated reports, naming what the size budget left out
          TRUNCATION_ALERT_BODY =
            '> The report reached the maximum token constraint (%<limit>d kB) and was truncated: ' \
              '%<deficit_files>d deficit file(s) and %<bypass_files>d bypass file(s) omitted or cut short. ' \
              'Lowest-coverage files are listed first; resolve the deficits above to reveal the remaining ' \
              "ones in subsequent test runs.\n"
          public_constant(:TRUNCATION_ALERT_BODY)
          # Bytes kept free, beyond the notice itself, for the blank-line separators the
          # sections write outside the admission check.
          SEPARATOR_MARGIN = 4
          public_constant(:SEPARATOR_MARGIN)

          # @param buffer [StringIO] The report being composed.
          # @param limit_kb [Integer] The configured ceiling for the whole file, in kB.
          # @param file_count [Integer] The number of files in the result - the most any notice
          #   could name, so the reserve is sized for the widest possible notice up front.
          sig { params(buffer: StringIO, limit_kb: Integer, file_count: Integer).void }
          def initialize(buffer, limit_kb, file_count)
            @buffer = buffer
            @limit_kb = limit_kb
            reserved_bytes = notice(file_count, file_count).bytesize + SEPARATOR_MARGIN
            admissible_bytes = (limit_kb * BYTES_PER_KB) - reserved_bytes
            @admissible_bytes = T.let(admissible_bytes, Integer)
          end

          # Appends the fragment when the report stays within the admissible size.
          #
          # @param fragment [String] The Markdown fragment to append.
          # @return [Boolean] Whether the fragment was written.
          sig { params(fragment: String).returns(T::Boolean) }
          def admit(fragment)
            fits = fragment.bytesize <= remaining_bytes
            write(fragment) if fits
            fits
          end

          # @return [Integer] The bytes {#admit} still has room for; negative once the separators
          #   written outside the admission check have used part of the reserve.
          sig { returns(Integer) }
          def remaining_bytes
            @admissible_bytes - @buffer.string.bytesize
          end

          # Appends a fragment regardless of the budget: the header and the paragraph separators
          # (which the reserve accounts for) are always present.
          #
          # @param fragment [String] The Markdown fragment to append.
          # @return [void]
          sig { params(fragment: String).void }
          def write(fragment)
            @buffer.write(fragment)
          end

          # Appends the truncation notice naming what the budget left out, when it left out
          # anything; a report that fit carries no notice.
          #
          # @param omitted_deficit_files [Integer] Deficit files omitted or cut short.
          # @param omitted_bypass_files [Integer] Bypass files omitted or cut short.
          # @return [void]
          sig { params(omitted_deficit_files: Integer, omitted_bypass_files: Integer).void }
          def write_notice(omitted_deficit_files, omitted_bypass_files)
            return if (omitted_deficit_files + omitted_bypass_files).zero?

            write(notice(omitted_deficit_files, omitted_bypass_files))
          end

          private

          sig { params(deficit_files: Integer, bypass_files: Integer).returns(String) }
          def notice(deficit_files, bypass_files)
            body = format(
              TRUNCATION_ALERT_BODY,
              limit: @limit_kb,
              deficit_files: deficit_files,
              bypass_files: bypass_files
            )
            "#{TRUNCATION_ALERT_HEADING}#{body}"
          end
        end
      end
    end
  end
end
