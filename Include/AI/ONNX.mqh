//+------------------------------------------------------------------+
//|                                                         ONNX.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|      Local MT5 ONNX Runtime Loader, Validator & Inference        |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_AI_ONNX_MQH__
#define __OB_MAAT_AI_ONNX_MQH__

#include "../Core/Contracts.mqh"

//+------------------------------------------------------------------+
//| ONNX Model Specification & Validation Contract                   |
//+------------------------------------------------------------------+
struct ONNXModelSpec
{
   string model_key;
   string file_path;
   string version;
   string expected_sha256;
   string input_name;
   string output_name;
   int    input_dim;
   int    output_dim;
   bool   required;

   void Reset()
   {
      model_key       = "";
      file_path       = "";
      version         = "1.0.0";
      expected_sha256 = "";
      input_name      = "features";
      output_name     = "probabilities";
      input_dim       = 24;
      output_dim      = 3;
      required        = false;
   }
};

//+------------------------------------------------------------------+
//| Local MT5 ONNX Model Runner (No WebRequest / No External API)    |
//+------------------------------------------------------------------+
class CONNXModelRunner
{
private:
   ONNXModelSpec      m_spec;
   long               m_handle;
   ENUM_SYSTEM_STATUS m_status;
   string             m_last_error;
   double             m_last_inference_ms;
   datetime           m_last_inference_at;
   string             m_computed_sha256;

   bool               ResolveFileLocation(const string rel_path, int &common_flag) const
   {
      bool has_local  = FileIsExist(rel_path, 0);
      bool has_common = FileIsExist(rel_path, FILE_COMMON);
      if(has_local && has_common)
      {
         long t_local  = (long)FileGetInteger(rel_path, FILE_MODIFY_DATE, false);
         long t_common = (long)FileGetInteger(rel_path, FILE_MODIFY_DATE, true);
         common_flag   = (t_common > t_local) ? FILE_COMMON : 0;
         return true;
      }
      if(has_local)
      {
         common_flag = 0;
         return true;
      }
      if(has_common)
      {
         common_flag = FILE_COMMON;
         return true;
      }
      return false;
   }

   bool               ComputeFileSHA256(const string rel_path, const int common_flag, string &out_hex)
   {
      out_hex = "";
      int fh = FileOpen(rel_path, FILE_READ | FILE_BIN | common_flag);
      if(fh == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Cannot open ONNX file for checksum: %s (err=%d)", rel_path, GetLastError());
         return false;
      }

      ulong fsize = FileSize(fh);
      if(fsize == 0 || fsize > 100 * 1024 * 1024) // 100 MB safety cap for 1 GB VPS
      {
         FileClose(fh);
         m_last_error = StringFormat("Invalid ONNX file size (%I64u bytes): %s", fsize, rel_path);
         return false;
      }

      uchar data[];
      ArrayResize(data, (int)fsize);
      uint read_bytes = FileReadArray(fh, data, 0, (int)fsize);
      FileClose(fh);

      if(read_bytes != (uint)fsize)
      {
         m_last_error = StringFormat("Failed to read ONNX file bytes (%u/%I64u): %s", read_bytes, fsize, rel_path);
         return false;
      }

      uchar empty_key[];
      uchar hash[];
      int hash_len = CryptEncode(CRYPT_HASH_SHA256, data, empty_key, hash);
      if(hash_len <= 0)
      {
         m_last_error = StringFormat("SHA-256 computation failed (err=%d)", GetLastError());
         return false;
      }

      for(int i = 0; i < hash_len; i++)
         out_hex += StringFormat("%02x", hash[i]);

      return true;
   }

   bool               ValidateModelIO()
   {
      if(m_handle == INVALID_HANDLE)
         return false;

      long in_count  = OnnxGetInputCount(m_handle);
      long out_count = OnnxGetOutputCount(m_handle);
      if(in_count < 1 || out_count < 1)
      {
         m_last_error = StringFormat("Invalid ONNX tensor counts (in=%I64d, out=%I64d)", in_count, out_count);
         return false;
      }

      string actual_in_name = OnnxGetInputName(m_handle, 0);
      if(StringLen(m_spec.input_name) > 0 && actual_in_name != m_spec.input_name)
      {
         m_last_error = StringFormat("Input tensor name mismatch: expected '%s', got '%s'", m_spec.input_name, actual_in_name);
         return false;
      }

      string actual_out_name = OnnxGetOutputName(m_handle, 0);
      if(StringLen(m_spec.output_name) > 0 && actual_out_name != m_spec.output_name)
      {
         m_last_error = StringFormat("Output tensor name mismatch: expected '%s', got '%s'", m_spec.output_name, actual_out_name);
         return false;
      }

      OnnxTypeInfo in_info;
      if(!OnnxGetInputTypeInfo(m_handle, 0, in_info))
      {
         m_last_error = "Failed to inspect ONNX input type info";
         return false;
      }
      if(in_info.type != ONNX_TYPE_TENSOR || in_info.tensor.data_type != ONNX_DATA_TYPE_FLOAT)
      {
         m_last_error = "ONNX input tensor must be float32 tensor";
         return false;
      }

      OnnxTypeInfo out_info;
      if(!OnnxGetOutputTypeInfo(m_handle, 0, out_info))
      {
         m_last_error = "Failed to inspect ONNX output type info";
         return false;
      }
      if(out_info.type != ONNX_TYPE_TENSOR || out_info.tensor.data_type != ONNX_DATA_TYPE_FLOAT)
      {
         m_last_error = "ONNX output tensor must be float32 tensor";
         return false;
      }

      // Validate dimension compatibility (allow dynamic batch -1 or 1)
      int in_dims = ArraySize(in_info.tensor.dimensions);
      if(in_dims != 2 || (in_info.tensor.dimensions[1] > 0 && in_info.tensor.dimensions[1] != m_spec.input_dim))
      {
         m_last_error = StringFormat("ONNX input shape mismatch (expected [1,%d])", m_spec.input_dim);
         return false;
      }

      int out_dims = ArraySize(out_info.tensor.dimensions);
      if(out_dims != 2 || (out_info.tensor.dimensions[1] > 0 && out_info.tensor.dimensions[1] != m_spec.output_dim))
      {
         m_last_error = StringFormat("ONNX output shape mismatch (expected [1,%d])", m_spec.output_dim);
         return false;
      }

      ulong in_shape[2];
      in_shape[0] = 1;
      in_shape[1] = (ulong)m_spec.input_dim;
      if(!OnnxSetInputShape(m_handle, 0, in_shape))
      {
         m_last_error = StringFormat("OnnxSetInputShape failed (err=%d)", GetLastError());
         return false;
      }

      ulong out_shape[2];
      out_shape[0] = 1;
      out_shape[1] = (ulong)m_spec.output_dim;
      if(!OnnxSetOutputShape(m_handle, 0, out_shape))
      {
         m_last_error = StringFormat("OnnxSetOutputShape failed (err=%d)", GetLastError());
         return false;
      }

      return true;
   }

public:
                      CONNXModelRunner()
   {
      m_spec.Reset();
      m_handle            = INVALID_HANDLE;
      m_status            = STATUS_NOT_AVAILABLE;
      m_last_error        = "Not initialized";
      m_last_inference_ms = 0.0;
      m_last_inference_at = 0;
      m_computed_sha256   = "";
   }

                     ~CONNXModelRunner()
   {
      Release();
   }

   bool               Init(const ONNXModelSpec &spec)
   {
      Release();
      m_spec = spec;

      if(StringLen(m_spec.file_path) == 0)
      {
         m_status     = STATUS_NOT_AVAILABLE;
         m_last_error = "Empty ONNX model path";
         return false;
      }

      int common_flag = 0;
      if(!ResolveFileLocation(m_spec.file_path, common_flag))
      {
         m_status     = STATUS_NOT_AVAILABLE;
         m_last_error = StringFormat("ONNX model absent: %s", m_spec.file_path);
         return false;
      }

      if(!ComputeFileSHA256(m_spec.file_path, common_flag, m_computed_sha256))
      {
         m_status = STATUS_ERROR;
         return false;
      }

      if(StringLen(m_spec.expected_sha256) > 0)
      {
         string expected_lower = m_spec.expected_sha256;
         StringToLower(expected_lower);
         if(m_computed_sha256 != expected_lower)
         {
            m_status     = STATUS_ERROR;
            m_last_error = StringFormat("ONNX SHA-256 mismatch for %s", m_spec.file_path);
            return false;
         }
      }

      uint create_flags = (common_flag == FILE_COMMON) ? ONNX_COMMON_FOLDER : ONNX_DEFAULT;
      m_handle = OnnxCreate(m_spec.file_path, create_flags);
      if(m_handle == INVALID_HANDLE)
      {
         m_status     = STATUS_ERROR;
         m_last_error = StringFormat("OnnxCreate failed for %s (err=%d)", m_spec.file_path, GetLastError());
         return false;
      }

      if(!ValidateModelIO())
      {
         Release();
         m_status = STATUS_ERROR;
         return false;
      }

      m_status     = STATUS_ACTIVE;
      m_last_error = "";
      return true;
   }

   void               Release()
   {
      if(m_handle != INVALID_HANDLE)
      {
         OnnxRelease(m_handle);
         m_handle = INVALID_HANDLE;
      }
      if(m_status == STATUS_ACTIVE)
         m_status = STATUS_INACTIVE;
   }

   bool               Run(const float &input_vec[], float &output_vec[])
   {
      if(m_status != STATUS_ACTIVE || m_handle == INVALID_HANDLE)
      {
         if(StringLen(m_last_error) == 0)
            m_last_error = "ONNX model not active";
         return false;
      }

      if(ArraySize(input_vec) != m_spec.input_dim)
      {
         m_last_error = StringFormat("Input vector size mismatch (%d != %d)", ArraySize(input_vec), m_spec.input_dim);
         return false;
      }

      for(int i = 0; i < m_spec.input_dim; i++)
      {
         if(!MathIsValidNumber(input_vec[i]))
         {
            m_last_error = StringFormat("Input feature[%d] is NaN/Inf", i);
            return false;
         }
      }

      ArrayResize(output_vec, m_spec.output_dim);
      ArrayInitialize(output_vec, 0.0f);

      ulong t0 = GetMicrosecondCount();
      bool ok = OnnxRun(m_handle, ONNX_NO_CONVERSION, input_vec, output_vec);
      ulong dt = GetMicrosecondCount() - t0;

      m_last_inference_ms = (double)dt / 1000.0;
      m_last_inference_at = TimeCurrent();

      if(!ok)
      {
         m_last_error = StringFormat("OnnxRun failed (err=%d)", GetLastError());
         return false;
      }

      for(int i = 0; i < m_spec.output_dim; i++)
      {
         if(!MathIsValidNumber(output_vec[i]))
         {
            m_last_error = StringFormat("ONNX output[%d] is NaN/Inf", i);
            return false;
         }
      }

      m_last_error = "";
      return true;
   }

   static string      SanitizeSymbolToken(const string symbol)
   {
      int len = StringLen(symbol);
      if(len <= 0)
         return "UNKNOWN";

      string out = "";
      for(int i = 0; i < len; i++)
      {
         ushort ch = StringGetCharacter(symbol, i);
         if(ch < 32 || ch == '/' || ch == '\\' || ch == ':' || ch == '*' ||
            ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|' || ch == ' ')
            out += "_";
         else
            out += ShortToString(ch);
      }
      return (StringLen(out) > 0) ? out : "UNKNOWN";
   }

   static bool        IsJsonNumberChar(const ushort ch)
   {
      return ((ch >= '0' && ch <= '9') || ch == '.' || ch == '-' || ch == '+' || ch == 'e' || ch == 'E');
   }

   // Minimal JSON number reader for Models/calibration*.json (no external parser needed)
   static bool        ReadJsonNumber(const string rel_path, const string key, double &out_value)
   {
      out_value = 0.0;
      const int common_flag = FileIsExist(rel_path, 0) ? 0 : FILE_COMMON;
      if(!FileIsExist(rel_path, common_flag))
         return false;

      int fh = FileOpen(rel_path, FILE_READ | FILE_TXT | FILE_ANSI | common_flag);
      if(fh == INVALID_HANDLE)
         return false;

      string txt = "";
      while(!FileIsEnding(fh) && StringLen(txt) < 65536)
         txt += FileReadString(fh) + "\n";
      FileClose(fh);

      const string needle = "\"" + key + "\"";
      const int pos = StringFind(txt, needle);
      if(pos < 0)
         return false;

      const int colon = StringFind(txt, ":", pos + StringLen(needle));
      if(colon < 0)
         return false;

      const int len = StringLen(txt);
      int start = colon + 1;
      while(start < len && StringGetCharacter(txt, start) <= ' ') // skip whitespace
         start++;

      int end = start;
      while(end < len && IsJsonNumberChar(StringGetCharacter(txt, end)))
         end++;

      if(end <= start)
         return false;

      const double value = StringToDouble(StringSubstr(txt, start, end - start));
      if(!MathIsValidNumber(value))
         return false;

      out_value = value;
      return true;
   }

   // Resolve calibration temperature: per-symbol file first, then shared file
   static double      ResolveCalibrationTemperature(const string key, const string symbol)
   {
      double value = 0.0;
      const string sym_token = SanitizeSymbolToken(symbol);
      if(StringLen(sym_token) > 0 && sym_token != "UNKNOWN"
         && ReadJsonNumber("Models/calibration_" + sym_token + ".json", key, value))
         return value; // Range clamp happens once in CAIDirectionAdapter::Init()
      if(ReadJsonNumber("Models/calibration.json", key, value))
         return value;
      return 1.0; // No calibration available: raw probabilities
   }

   static bool        ModelFileExists(const string rel_path)
   {
      if(StringLen(rel_path) == 0)
         return false;
      return (FileIsExist(rel_path, 0) || FileIsExist(rel_path, FILE_COMMON));
   }

   static string      ResolveSymbolModelPath(const string base_prefix, const string symbol, const string version_suffix = "_v1.onnx")
   {
      string sym_token = SanitizeSymbolToken(symbol);
      if(StringLen(sym_token) > 0 && sym_token != "UNKNOWN")
      {
         string sym_path = base_prefix + "_" + sym_token + version_suffix;
         if(ModelFileExists(sym_path))
            return sym_path;
      }
      return base_prefix + version_suffix;
   }

   // Extract a JSON object block "{...}" for a given key starting from search_from
   static bool        ExtractJsonObjectBlock(const string &txt, const string key, const int search_from, string &out_block)
   {
      out_block = "";
      const string needle = "\"" + key + "\"";
      const int pos = StringFind(txt, needle, search_from);
      if(pos < 0)
         return false;
      const int colon = StringFind(txt, ":", pos + StringLen(needle));
      if(colon < 0)
         return false;
      const int brace_start = StringFind(txt, "{", colon + 1);
      if(brace_start < 0)
         return false;

      const int len = StringLen(txt);
      int depth = 0;
      bool in_str = false;
      for(int i = brace_start; i < len; i++)
      {
         ushort ch = StringGetCharacter(txt, i);
         if(ch == '"' && (i == 0 || StringGetCharacter(txt, i - 1) != '\\'))
            in_str = !in_str;
         if(in_str)
            continue;
         if(ch == '{')
            depth++;
         else if(ch == '}')
         {
            depth--;
            if(depth == 0)
            {
               out_block = StringSubstr(txt, brace_start, i - brace_start + 1);
               return true;
            }
         }
      }
      return false;
   }

   static bool        ExtractJsonStringValue(const string &txt, const string key, string &out_val)
   {
      out_val = "";
      const string needle = "\"" + key + "\"";
      const int pos = StringFind(txt, needle);
      if(pos < 0)
         return false;
      const int colon = StringFind(txt, ":", pos + StringLen(needle));
      if(colon < 0)
         return false;
      const int q1 = StringFind(txt, "\"", colon + 1);
      if(q1 < 0)
         return false;
      const int q2 = StringFind(txt, "\"", q1 + 1);
      if(q2 < 0)
         return false;
      out_val = StringSubstr(txt, q1 + 1, q2 - q1 - 1);
      return true;
   }

   // DEF-009: Resolve expected file, version, and SHA-256 from Models/manifest.json
   static bool        ResolveManifestModelSpec(const string model_key,
                                               const string symbol,
                                               string &out_file,
                                               string &out_version,
                                               string &out_sha256)
   {
      out_file    = "";
      out_version = "1.0.0";
      out_sha256  = "";

      const string manifest_path = "Models/manifest.json";
      bool has_local  = FileIsExist(manifest_path, 0);
      bool has_common = FileIsExist(manifest_path, FILE_COMMON);
      if(!has_local && !has_common)
         return false;

      int common_flag = 0;
      if(has_local && has_common)
      {
         long t_local  = (long)FileGetInteger(manifest_path, FILE_MODIFY_DATE, false);
         long t_common = (long)FileGetInteger(manifest_path, FILE_MODIFY_DATE, true);
         common_flag   = (t_common > t_local) ? FILE_COMMON : 0;
      }
      else if(has_common)
         common_flag = FILE_COMMON;

      int fh = FileOpen(manifest_path, FILE_READ | FILE_TXT | FILE_ANSI | common_flag);
      if(fh == INVALID_HANDLE)
         return false;

      string txt = "";
      while(!FileIsEnding(fh) && StringLen(txt) < 262144)
         txt += FileReadString(fh) + "\n";
      FileClose(fh);

      string target_block = "";
      const string sym_token = SanitizeSymbolToken(symbol);
      string sym_models_block = "";
      if(StringLen(sym_token) > 0 && sym_token != "UNKNOWN" &&
         ExtractJsonObjectBlock(txt, "symbol_models", 0, sym_models_block))
      {
         string sym_block = "";
         if(ExtractJsonObjectBlock(sym_models_block, sym_token, 0, sym_block))
            ExtractJsonObjectBlock(sym_block, model_key, 0, target_block);
      }

      if(StringLen(target_block) == 0)
      {
         string models_block = "";
         if(ExtractJsonObjectBlock(txt, "models", 0, models_block))
            ExtractJsonObjectBlock(models_block, model_key, 0, target_block);
      }

      if(StringLen(target_block) == 0)
         return false;

      ExtractJsonStringValue(target_block, "file", out_file);
      string ver = "";
      if(ExtractJsonStringValue(target_block, "version", ver) && StringLen(ver) > 0)
         out_version = ver;
      ExtractJsonStringValue(target_block, "sha256", out_sha256);
      return (StringLen(out_file) > 0);
   }

   ENUM_SYSTEM_STATUS GetStatus() const          { return m_status; }
   string             GetModelVersion() const    { return m_spec.version; }
   string             GetFilePath() const        { return m_spec.file_path; }
   string             GetComputedSHA256() const  { return m_computed_sha256; }
   double             GetLastInferenceMs() const { return m_last_inference_ms; }
   datetime           GetLastInferenceAt() const { return m_last_inference_at; }
   string             GetLastErrorText() const   { return m_last_error; }
   bool               IsActive() const           { return (m_status == STATUS_ACTIVE && m_handle != INVALID_HANDLE); }
};

#endif // __OB_MAAT_AI_ONNX_MQH__
