require "zip"

class SourceFetcher
  class ZipStrategy < SourceFetcher
    MAX_BYTES = 500 * 1024 * 1024
    MAX_UNCOMPRESSED_BYTES = 5000 * 1024 * 1024
    MAX_ENTRIES = 20_000
    CHUNK_BYTES = 64 * 1024

    def self.upload_dir
      Rails.root.join("tmp", "analyses", "uploads")
    end

    def self.upload_path(stored_name)
      upload_dir.join(File.basename(stored_name.to_s))
    end

    def initialize(analysis)
      super
      @zip_path = analysis.upload_filename.presence && self.class.upload_path(analysis.upload_filename).to_s
    end

    private

    def acquire_source!
      validate_zip!
      extract_zip
    ensure
      File.delete(@zip_path) if @zip_path && File.exist?(@zip_path)
    end

    def validate_zip!
      raise FetchError, "Uploaded archive is missing" unless @zip_path && File.exist?(@zip_path)

      size = File.size(@zip_path)
      return if size <= MAX_BYTES

      raise FetchError, "Archive exceeds #{MAX_BYTES / 1024 / 1024} MB limit (got #{(size / 1024.0 / 1024.0).round(1)} MB)"
    end

    def extract_zip
      make_tmp_dir!("solid_audit_zip_")
      base = File.realpath(@tmp_dir)
      Rails.logger.info "[SourceFetcher::ZipStrategy] Extracting Ruby files from #{@zip_path} (#{File.size(@zip_path)} bytes) into #{base}"

      extracted = 0
      budget = MAX_UNCOMPRESSED_BYTES

      Zip::File.open(@zip_path) do |archive|
        raise FetchError, "Archive contains too many entries (>#{MAX_ENTRIES})" if archive.size > MAX_ENTRIES

        archive.each do |entry|
          next unless ruby_source?(entry)

          dest = File.expand_path(entry_name(entry), base)
          unless dest.start_with?(base + File::SEPARATOR)
            raise FetchError, "Archive contains an entry outside the extraction directory: #{entry.name}"
          end

          FileUtils.mkdir_p(File.dirname(dest))
          budget -= copy_entry(entry, dest, budget)
          extracted += 1
        end
      end

      @root = single_top_directory(base) || base
      Rails.logger.info "[SourceFetcher::ZipStrategy] Extracted #{extracted} Ruby files (#{((MAX_UNCOMPRESSED_BYTES - budget) / 1024.0 / 1024.0).round(1)} MB), project root #{@root}"
    rescue Zip::Error => e
      Rails.logger.error "[SourceFetcher::ZipStrategy] Zip extract failed: #{e.message}"
      cleanup
      raise FetchError, "Failed to extract ZIP: #{e.message}"
    end

    def entry_name(entry)
      entry.name.tr("\\", "/")
    end

    def ruby_source?(entry)
      name = entry_name(entry)
      return false unless entry.file? && name.end_with?(".rb")

      !name.start_with?("__MACOSX/") && !File.basename(name).start_with?("._")
    end

    def copy_entry(entry, dest, budget)
      written = 0
      entry.get_input_stream do |input|
        File.open(dest, "wb") do |out|
          while (chunk = input.read(CHUNK_BYTES))
            written += chunk.bytesize
            raise FetchError, "Archive uncompressed size exceeds the limit" if written > budget

            out.write(chunk)
          end
        end
      end
      written
    end

    def single_top_directory(base)
      children = Dir.children(base)
      return unless children.size == 1

      candidate = File.join(base, children.first)
      candidate if File.directory?(candidate) && !File.symlink?(candidate)
    end
  end
end
