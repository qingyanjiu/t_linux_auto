#!/usr/bin/env bash
# hf download hf://Comfy-Org/MiniMax-H3/diffusion_models/minimax_h3_ref2va_pruned_int8_convrot.safetensors --local-dir .
# hf download hf://Comfy-Org/MiniMax-H3/loras/pika_h3_flex_fl2va_v1_bf16.safetensors --local-dir .
# hf download hf://Comfy-Org/MiniMax-H3/loras/minimax_h3_fl2v_turbo_4step_v1.0_768p_comfyui_bf16.safetensors --local-dir .
hf download hf://Comfy-Org/MiniMax-H3/vae/minimax_h3_video_vae_int8_convrot.safetensors --local-dir .
hf download hf://Comfy-Org/MiniMax-H3/vae/minimax_h3_audio_vae_fp32.safetensors --local-dir .
hf download hf://Comfy-Org/MiniMax-H3/text_encoders/qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors --local-dir .
hf download hf://Comfy-Org/MiniMax-H3/loras/minimax_h3_ref2v_turbo_4step_v0.1_comfyui_bf16.safetensors --local-dir .
hf download hf://Comfy-Org/MiniMax-H3/loras/pika_h3_flex_ref2va_v1_bf16.safetensors --local-dir .