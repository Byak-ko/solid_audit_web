require "zip"

class SourceFetcher
  class ZipStrategy < SourceFetcher
    MAX_BYTES = 50 * 1024 * 1024
    MAX_UNCOMPRESSED_BYTES = 500 * 1024 * 1024
    MAX_ENTRIES = 20_000

    def initialize(analysis)
      super
      @analysis = analysis
      @zip_path = analysis.upload_filename && upload_path_for(analysis)
    end

    private

    def upload_path_for(analysis)
      Rails.root.join("tmp", "analyses", "uploads", analysis.upload_filename).to_s
    end

    def acquire_source!
      validate_zip!
      extract_zip
    ensure
      File.delete(@zip_path) if @zip_path && File.exist?(@zip_path)
    end

    def validate_zip!
      raise FetchError, "Uploaded archive is missing" unless @zip_path && File.exist?(@zip_path)
      size = File.size(@zip_path)
      if size > MAX_BYTES
        raise FetchError, "Archive exceeds 50 MB limit (got #{(size / 1024.0 / 1024.0).round(1)} MB)"
      end
    end

    def extract_zip
      make_tmp_dir!("solid_audit_zip_")
      tmp_realpath = File.realpath(@tmp_dir)
      Rails.logger.info "[SourceFetcher::ZipStrategy] Extracting #{@zip_path} (#{File.size(@zip_path)} bytes) into #{tmp_realpath}"

      total_uncompressed = 0
      entry_count = 0

      Zip::File.open(@zip_path) do |archive|
        archive.each do |entry|
          entry_count += 1
          if entry_count > MAX_ENTRIES
            raise FetchError, "Archive contains too many entries (>#{MAX_ENTRIES})"
          end

          total_uncompressed += entry.size
          if total_uncompressed > MAX_UNCOMPRESSED_BYTES
            raise FetchError, "Archive uncompressed size exceeds limit"
          end

          dest = File.expand_path(entry.name, tmp_realpath)
          unless dest.start_with?(tmp_realpath + File::SEPARATOR) || dest == tmp_realpath
            raise FetchError, "Archive contains an entry outside the extraction directory: #{entry.name}"
          end

          if entry.directory?
            FileUtils.mkdir_p(dest)
          elsif entry.file?
            FileUtils.mkdir_p(File.dirname(dest))
            entry.extract(dest) { true }
          end
        end
      end

      Rails.logger.info "[SourceFetcher::ZipStrategy] Extracted #{entry_count} entries (#{(total_uncompressed / 1024.0 / 1024.0).round(1)} MB) into #{tmp_realpath}"
    rescue Zip::Error => e
      Rails.logger.error "[SourceFetcher::ZipStrategy] Zip extract failed: #{e.message}"
      cleanup
      raise FetchError, "Failed to extract ZIP: #{e.message}"
    end
  end
end
