//+------------------------------------------------------------------+
//|                                                         ONNX.mqh |
//|                         OB-MAAT (OmniBrain Multi-Asset Trader)   |
//|   Native MQL5 Binary Model (.obm OBM2) Loader & Inference Engine |
//|   (Zero ONNX Runtime / Zero Python Service Dependency)           |
//+------------------------------------------------------------------+
#ifndef __OB_MAAT_AI_ONNX_MQH__
#define __OB_MAAT_AI_ONNX_MQH__

#include "../Core/Contracts.mqh"

#define OB_OBM_HEADER_BYTES   24
#define OB_OBM_MAX_FILE_BYTES (25 * 1024 * 1024)
#define OB_OBM_MAX_TREES      2000
#define OB_OBM_MAX_NODES      500000
#define OB_OBM_MAX_DEPTH      256

union _OBMBytes32
{
   uint  u;
   int   i;
   float f;
};

//+------------------------------------------------------------------+
//| Model Specification & Validation Contract                        |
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
      version         = "2.0.0";
      expected_sha256 = "";
      input_name      = "features";
      output_name     = "probabilities";
      input_dim       = 24;
      output_dim      = 3;
      required        = false;
   }
};

//+------------------------------------------------------------------+
//| Native Pure-MQL5 OBM2 Model Runner (Zero External Runtime)       |
//+------------------------------------------------------------------+
class CONNXModelRunner
{
private:
   ONNXModelSpec      m_spec;
   bool               m_loaded;
   ENUM_SYSTEM_STATUS m_status;
   string             m_last_error;
   double             m_last_inference_ms;
   datetime           m_last_inference_at;
   string             m_computed_sha256;

   // OBM2 flat model state
   int                m_n_features;
   int                m_n_classes;
   int                m_n_trees;
   int                m_total_nodes;
   double             m_model_temperature;
   double             m_scaler_mean[];
   double             m_scaler_scale[];
   int                m_tree_offsets[];
   int                m_node_left[];
   int                m_node_right[];
   int                m_node_feat[];
   float              m_node_thresh[];
   float              m_node_probs[];

   static ushort      ReadU16(const uchar &buf[], const int pos)
   {
      return (ushort)((uint)buf[pos] | ((uint)buf[pos + 1] << 8));
   }

   static uint        ReadU32(const uchar &buf[], const int pos)
   {
      return ((uint)buf[pos] |
              ((uint)buf[pos + 1] << 8) |
              ((uint)buf[pos + 2] << 16) |
              ((uint)buf[pos + 3] << 24));
   }

   static int         ReadI32(const uchar &buf[], const int pos)
   {
      _OBMBytes32 c;
      c.u = ReadU32(buf, pos);
      return c.i;
   }

   static float       ReadF32(const uchar &buf[], const int pos)
   {
      _OBMBytes32 c;
      c.u = ReadU32(buf, pos);
      return c.f;
   }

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

   bool               LoadAndValidateOBM(const string rel_path, const int common_flag)
   {
      int fh = FileOpen(rel_path, FILE_READ | FILE_BIN | common_flag);
      if(fh == INVALID_HANDLE)
      {
         m_last_error = StringFormat("Cannot open OBM2 model: %s (err=%d)", rel_path, GetLastError());
         return false;
      }

      ulong fsize = FileSize(fh);
      if(fsize < OB_OBM_HEADER_BYTES || fsize > OB_OBM_MAX_FILE_BYTES)
      {
         FileClose(fh);
         m_last_error = StringFormat("Invalid OBM2 file size (%I64u bytes): %s", fsize, rel_path);
         return false;
      }

      uchar data[];
      ArrayResize(data, (int)fsize);
      uint read_bytes = FileReadArray(fh, data, 0, (int)fsize);
      FileClose(fh);

      if(read_bytes != (uint)fsize)
      {
         m_last_error = StringFormat("Failed to read OBM2 bytes (%u/%I64u): %s", read_bytes, fsize, rel_path);
         return false;
      }

      // Compute SHA-256 and enforce manifest checksum
      uchar empty_key[];
      uchar hash[];
      int hash_len = CryptEncode(CRYPT_HASH_SHA256, data, empty_key, hash);
      if(hash_len <= 0)
      {
         m_last_error = StringFormat("SHA-256 computation failed (err=%d)", GetLastError());
         return false;
      }
      m_computed_sha256 = "";
      for(int i = 0; i < hash_len; i++)
         m_computed_sha256 += StringFormat("%02x", hash[i]);

      if(StringLen(m_spec.expected_sha256) > 0)
      {
         string expected_lower = m_spec.expected_sha256;
         StringToLower(expected_lower);
         if(m_computed_sha256 != expected_lower)
         {
            m_last_error = StringFormat("OBM2 SHA-256 mismatch for %s", rel_path);
            return false;
         }
      }

      // Validate OBM2 24-byte header
      if(data[0] != 'O' || data[1] != 'B' || data[2] != 'M' || data[3] != '2')
      {
         m_last_error = StringFormat("Invalid OBM2 magic header in %s", rel_path);
         return false;
      }

      int fmt_ver    = (int)ReadU16(data, 4);
      int model_type = (int)ReadU16(data, 6);
      int n_feat     = (int)ReadU16(data, 8);
      int n_cls      = (int)ReadU16(data, 10);
      uint n_trees_u = ReadU32(data, 12);
      uint n_nodes_u = ReadU32(data, 16);
      float temp_f   = ReadF32(data, 20);

      if(fmt_ver != 2 || model_type != 1)
      {
         m_last_error = StringFormat("Unsupported OBM2 version/type (v=%d, type=%d)", fmt_ver, model_type);
         return false;
      }
      if(n_feat != m_spec.input_dim || n_cls != m_spec.output_dim)
      {
         m_last_error = StringFormat("OBM2 shape mismatch: got (%d,%d), expected (%d,%d)",
                                     n_feat, n_cls, m_spec.input_dim, m_spec.output_dim);
         return false;
      }
      if(n_trees_u == 0 || n_trees_u > OB_OBM_MAX_TREES || n_nodes_u == 0 || n_nodes_u > OB_OBM_MAX_NODES)
      {
         m_last_error = StringFormat("OBM2 tree/node bounds exceeded (trees=%u, nodes=%u)", n_trees_u, n_nodes_u);
         return false;
      }
      if(!MathIsValidNumber(temp_f) || temp_f <= 0.0f)
      {
         m_last_error = "OBM2 invalid temperature";
         return false;
      }

      int n_trees     = (int)n_trees_u;
      int total_nodes = (int)n_nodes_u;
      ulong expected_bytes = (ulong)OB_OBM_HEADER_BYTES +
                             4ULL * (ulong)(2 * n_feat + n_trees + 4 * total_nodes + total_nodes * n_cls);
      if(fsize != expected_bytes)
      {
         m_last_error = StringFormat("OBM2 truncated/corrupt size (%I64u != %I64u)", fsize, expected_bytes);
         return false;
      }

      m_n_features        = n_feat;
      m_n_classes         = n_cls;
      m_n_trees           = n_trees;
      m_total_nodes       = total_nodes;
      m_model_temperature = (double)temp_f;

      ArrayResize(m_scaler_mean, m_n_features);
      ArrayResize(m_scaler_scale, m_n_features);
      ArrayResize(m_tree_offsets, m_n_trees);
      ArrayResize(m_node_left, m_total_nodes);
      ArrayResize(m_node_right, m_total_nodes);
      ArrayResize(m_node_feat, m_total_nodes);
      ArrayResize(m_node_thresh, m_total_nodes);
      ArrayResize(m_node_probs, m_total_nodes * m_n_classes);

      int pos = OB_OBM_HEADER_BYTES;
      for(int f = 0; f < m_n_features; f++)
      {
         float v = ReadF32(data, pos); pos += 4;
         if(!MathIsValidNumber(v)) { m_last_error = "OBM2 NaN scaler mean"; return false; }
         m_scaler_mean[f] = (double)v;
      }
      for(int f = 0; f < m_n_features; f++)
      {
         float v = ReadF32(data, pos); pos += 4;
         if(!MathIsValidNumber(v)) { m_last_error = "OBM2 NaN scaler scale"; return false; }
         m_scaler_scale[f] = (MathAbs((double)v) > 1e-12) ? (double)v : 1.0;
      }
      for(int t = 0; t < m_n_trees; t++)
      {
         int off = ReadI32(data, pos); pos += 4;
         if(off < 0 || off >= m_total_nodes) { m_last_error = "OBM2 tree offset out of bounds"; return false; }
         m_tree_offsets[t] = off;
      }
      for(int n = 0; n < m_total_nodes; n++) { m_node_left[n]  = ReadI32(data, pos); pos += 4; }
      for(int n = 0; n < m_total_nodes; n++) { m_node_right[n] = ReadI32(data, pos); pos += 4; }
      for(int n = 0; n < m_total_nodes; n++) { m_node_feat[n]  = ReadI32(data, pos); pos += 4; }
      for(int n = 0; n < m_total_nodes; n++) { m_node_thresh[n]= ReadF32(data, pos); pos += 4; }

      int total_probs = m_total_nodes * m_n_classes;
      for(int p = 0; p < total_probs; p++)
      {
         float pv = ReadF32(data, pos); pos += 4;
         if(!MathIsValidNumber(pv) || pv < 0.0f)
         {
            m_last_error = "OBM2 invalid node probability";
            return false;
         }
         m_node_probs[p] = pv;
      }

      // Structural node-bounds validation
      for(int n = 0; n < m_total_nodes; n++)
      {
         int feat = m_node_feat[n];
         if(feat == -1)
            continue;
         if(feat < 0 || feat >= m_n_features)
         {
            m_last_error = StringFormat("OBM2 node[%d] feature out of bounds (%d)", n, feat);
            return false;
         }
         if(m_node_left[n] < 0 || m_node_left[n] >= m_total_nodes ||
            m_node_right[n] < 0 || m_node_right[n] >= m_total_nodes)
         {
            m_last_error = StringFormat("OBM2 node[%d] child index out of bounds", n);
            return false;
         }
         if(!MathIsValidNumber(m_node_thresh[n]))
         {
            m_last_error = StringFormat("OBM2 node[%d] NaN threshold", n);
            return false;
         }
      }

      return true;
   }

public:
                      CONNXModelRunner()
   {
      m_spec.Reset();
      m_loaded            = false;
      m_status            = STATUS_NOT_AVAILABLE;
      m_last_error        = "Not initialized";
      m_last_inference_ms = 0.0;
      m_last_inference_at = 0;
      m_computed_sha256   = "";
      m_n_features        = 0;
      m_n_classes         = 0;
      m_n_trees           = 0;
      m_total_nodes       = 0;
      m_model_temperature = 1.0;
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
         m_last_error = "Empty model path";
         return false;
      }

      int common_flag = 0;
      if(!ResolveFileLocation(m_spec.file_path, common_flag))
      {
         m_status     = STATUS_NOT_AVAILABLE;
         m_last_error = StringFormat("OBM2 model absent: %s", m_spec.file_path);
         return false;
      }

      if(!LoadAndValidateOBM(m_spec.file_path, common_flag))
      {
         Release();
         m_status = STATUS_ERROR;
         return false;
      }

      m_loaded     = true;
      m_status     = STATUS_ACTIVE;
      m_last_error = "";
      return true;
   }

   void               Release()
   {
      m_loaded      = false;
      m_n_features  = 0;
      m_n_classes   = 0;
      m_n_trees     = 0;
      m_total_nodes = 0;
      ArrayFree(m_scaler_mean);
      ArrayFree(m_scaler_scale);
      ArrayFree(m_tree_offsets);
      ArrayFree(m_node_left);
      ArrayFree(m_node_right);
      ArrayFree(m_node_feat);
      ArrayFree(m_node_thresh);
      ArrayFree(m_node_probs);
      if(m_status == STATUS_ACTIVE)
         m_status = STATUS_INACTIVE;
   }

   bool               Run(const float &input_vec[], float &output_vec[])
   {
      if(m_status != STATUS_ACTIVE || !m_loaded || m_n_trees <= 0)
      {
         if(StringLen(m_last_error) == 0)
            m_last_error = "OBM2 model not active";
         return false;
      }

      if(ArraySize(input_vec) != m_spec.input_dim)
      {
         m_last_error = StringFormat("Input vector size mismatch (%d != %d)", ArraySize(input_vec), m_spec.input_dim);
         return false;
      }

      double xs[64];
      for(int i = 0; i < m_n_features; i++)
      {
         if(!MathIsValidNumber(input_vec[i]))
         {
            m_last_error = StringFormat("Input feature[%d] is NaN/Inf", i);
            return false;
         }
         xs[i] = ((double)input_vec[i] - m_scaler_mean[i]) / m_scaler_scale[i];
      }

      double acc[16];
      for(int c = 0; c < m_n_classes; c++)
         acc[c] = 0.0;

      ulong t0 = GetMicrosecondCount();
      for(int t = 0; t < m_n_trees; t++)
      {
         int node = m_tree_offsets[t];
         bool reached_leaf = false;
         for(int step = 0; step < OB_OBM_MAX_DEPTH; step++)
         {
            int feat = m_node_feat[node];
            if(feat < 0)
            {
               int base = node * m_n_classes;
               for(int c = 0; c < m_n_classes; c++)
                  acc[c] += (double)m_node_probs[base + c];
               reached_leaf = true;
               break;
            }
            if(xs[feat] <= (double)m_node_thresh[node])
               node = m_node_left[node];
            else
               node = m_node_right[node];
         }
         if(!reached_leaf)
         {
            m_last_error = "OBM2 tree traversal exceeded max depth";
            return false;
         }
      }
      ulong dt = GetMicrosecondCount() - t0;

      ArrayResize(output_vec, m_n_classes);
      double inv_trees = 1.0 / (double)m_n_trees;
      for(int c = 0; c < m_n_classes; c++)
      {
         output_vec[c] = (float)(acc[c] * inv_trees);
         if(!MathIsValidNumber(output_vec[c]))
         {
            m_last_error = StringFormat("OBM2 output[%d] is NaN/Inf", c);
            return false;
         }
      }

      m_last_inference_ms = (double)dt / 1000.0;
      m_last_inference_at = TimeCurrent();
      m_last_error        = "";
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
      while(start < len && StringGetCharacter(txt, start) <= ' ')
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
         return value;
      if(ReadJsonNumber("Models/calibration.json", key, value))
         return value;
      return 1.0;
   }

   static bool        ModelFileExists(const string rel_path)
   {
      if(StringLen(rel_path) == 0)
         return false;
      return (FileIsExist(rel_path, 0) || FileIsExist(rel_path, FILE_COMMON));
   }

   static string      ResolveSymbolModelPath(const string base_prefix, const string symbol, const string version_suffix = "_v2.obm")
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
      out_version = "2.0.0";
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
   bool               IsActive() const           { return (m_status == STATUS_ACTIVE && m_loaded); }
};

#endif // __OB_MAAT_AI_ONNX_MQH__
