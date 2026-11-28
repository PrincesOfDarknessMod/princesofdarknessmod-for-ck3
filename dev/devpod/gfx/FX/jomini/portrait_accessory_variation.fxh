Includes = {
	"jomini/texture_decals_base.fxh"
	"jomini/portrait_user_data.fxh"

	# CfV (POD)
	"GH_portrait_effects.fxh"
	# CfV end
}

PixelShader =
{
	TextureSampler PatternMask
	{
		Ref = PdxMeshCustomTexture0
		MagFilter = "Linear"
		MinFilter = "Linear"
		MipFilter = "Linear"
		SampleModeU = "Clamp"
		SampleModeV = "Clamp"
	}

	TextureSampler PatternColorPalette
	{
		Ref = PdxMeshCustomTexture1
		MagFilter = "Point"
		MinFilter = "Point"
		MipFilter = "Point"
		SampleModeU = "Wrap"
		SampleModeV = "Wrap"
	}

	TextureSampler PatternColorMasks
	{
		Ref = PdxMeshCustomTexture2
		MagFilter = "Linear"
		MinFilter = "Linear"
		MipFilter = "Linear"
		SampleModeU = "Wrap"
		SampleModeV = "Wrap"
		type = "2darray"
	}

	TextureSampler PatternNormalMaps
	{
		Ref = PdxMeshCustomTexture3
		MagFilter = "Linear"
		MinFilter = "Linear"
		MipFilter = "Linear"
		SampleModeU = "Wrap"
		SampleModeV = "Wrap"
		type = "2darray"
	}

	TextureSampler PatternPropertyMaps
	{
		Ref = PdxMeshCustomTexture4
		MagFilter = "Linear"
		MinFilter = "Linear"
		MipFilter = "Linear"
		SampleModeU = "Wrap"
		SampleModeV = "Wrap"
		type = "2darray"
	}

	Code
	[[
		#define SECOND_COLOR_MASK_OFFSET 4
		#ifdef VARIATIONS_ENABLED
			// Below this a pattern is one stretched texel at best, and denormals here divide as zero
			static const float PATTERN_MIN_SCALE = 1e-5f;
			struct SPatternOutput
			{
				float4	_Diffuse;
				float4	_Properties;
				float3	_Normal;
			};

			// CfV (POD)
			SPatternOutput ApplyPattern( float2 UV, SPatternDesc Desc, float RandomNumber, int MaskIndex, inout float OpacityMask, GH_SPortraitEffect PortraitEffect )
			{
				// Rotate and scale around (0.5,0.5)
				float2 Rotate = float2( cos( Desc._Rotation ), sin( Desc._Rotation ) );
				UV -= vec2( 0.5f);
				UV = float2( UV.x * Rotate.x - UV.y * Rotate.y, UV.x * Rotate.y + UV.y * Rotate.x );
				UV /= ( abs( Desc._Scale ) >= PATTERN_MIN_SCALE ? Desc._Scale : 1.0f );
				UV += vec2( 0.5f );
				UV += Desc._Offset;

				float4 ColorMask = PdxTex2D( PatternColorMasks, float3( UV, Desc._ColorMaskIndex ) );

				float4 PatternColor = float4( 1.0f, 1.0f, 1.0f, 0 );
				float4 PatternProperties = PdxTex2D( PatternPropertyMaps, float3( UV, Desc._PropertyMapIndex ) );
				float4 PatternNormalSample = PdxTex2D( PatternNormalMaps, float3( UV, Desc._NormalMapIndex ) );

				float MaskIndexOffset = MaskIndex + OverrideMaskIndexOffset;
				//If there is a second color mask, the color palette size should be 32-width
				#ifdef SECOND_COLOR_MASK
					float PaletteWidth = 32.0f;
				#else
					float PaletteWidth = 16.0f;
				#endif

				//Sample the color palette once for each channel in the mask
				for ( int i = 0; i < 4; ++i )
				{
					if ( ColorMask[i] > 0.0f )
					{
						// Select from 16-width color palette
						float3 Sample;
						// CfV (POD): using the older (pre-1.19) version of the script because the new one breaks our custom clothing colors
						if ( PatternColorOverrides[MaskIndex + i].a > 0.0f )
						{
							Sample = PatternColorOverrides[MaskIndex + i].rgb;
						}
						else
						{
							float HorizontalSample = ( MaskIndex * 4.0f ) + i;
							HorizontalSample = ( HorizontalSample + 0.5f ) / PaletteWidth;
							Sample = PdxTex2D( PatternColorPalette, float2( HorizontalSample, RandomNumber ) ).rgb;
							// CfV (POD)
							POD_SetScriptedClothingColors(Sample, MaskIndex + i, PortraitEffect);
						}
						PatternColor.rgb = lerp( PatternColor.rgb, Sample, ColorMask[i] );
						PatternColor.a = max( PatternColor.a, ColorMask[i] );
					}
				}

				SPatternOutput PatternOutput;
				PatternOutput._Diffuse = PatternColor;
				PatternOutput._Diffuse.a = Desc._UseOpacity ? PatternNormalSample.b : 1.0f; // Set alpha (normalmap blue channel)
				PatternOutput._Normal = UnpackDecalNormal( PatternNormalSample, PatternColor.a );
				PatternOutput._Properties = PatternProperties;

				OpacityMask = min( ( ColorMask[0] + ColorMask[1] + ColorMask[2] + ColorMask[3] ), 1 );
				return PatternOutput;
			}

			// CfV (POD)
			void ApplyVariationPatterns( in VS_OUTPUT_PDXMESHPORTRAIT Input, inout float4 Diffuse, inout float4 Properties, inout float3 NormalSample, in float4 SecondColorMask, GH_SPortraitEffect PortraitEffect, inout float NormalUVChannel )
			{
				float4 Mask = PdxTex2D( PatternMask, Input.UV0 );
				float4 PatternDiffuse = float4( 1.0f, 1.0f, 1.0f, 1.0f );
				float3 PatternNormal = float3( 0.0f, 0.0f, 1.0f );
				float4 PatternProperties = Properties;
				PatternProperties.r = 1.0f;

				float RandomNumber = GetRandomNumber( Input.InstanceIndex );
				// CfV (POD): using the older (pre-1.19) version of the script because the new one breaks our custom clothing colors
				for( int i = 0; i < 4; ++i )
				{
					if( Mask[i] > 0.0f )
					{
						SPatternDesc Desc = GetPatternDesc( Input.InstanceIndex, i );
						// A zero scale is how a pattern is hidden, and dividing the UVs by it yields a NaN no later mask can remove.
						// Thresholded rather than compared to zero because a denormal flushes to zero in the divide but not in a comparison
						if( abs( Desc._Scale ) < PATTERN_MIN_SCALE )
						{
							continue;
						}

						float OpacityMask = 0;
						// CfV (POD)
						// using the older (pre-1.19) version of the script because the new one breaks our custom clothing colors
						SPatternOutput PatternOutput = ApplyPattern( Input.UV1, GetPatternDesc( Input.InstanceIndex, i ), RandomNumber, i, OpacityMask, PortraitEffect );

						PatternDiffuse = lerp( PatternDiffuse, PatternOutput._Diffuse, Mask[i] * OpacityMask);
						PatternNormal = lerp( PatternNormal, PatternOutput._Normal.rgb, Mask[i] * OpacityMask);
						PatternProperties = lerp( PatternProperties, PatternOutput._Properties, Mask[i] * OpacityMask);
						NormalUVChannel = lerp( NormalUVChannel, 1.0f, Mask[i] * OpacityMask);
					}
				}

				//Currently, we're only using 2 channels, leaving 2 channels available.
				#ifdef SECOND_COLOR_MASK
					for( int i = 0; i < 2; ++i )
					{
						if( SecondColorMask[i] > 0.0f )
						{
							SPatternDesc Desc = GetSecondPatternDesc( Input.InstanceIndex, i );
							if( abs( Desc._Scale ) < PATTERN_MIN_SCALE )
							{
								continue;
							}

							float OpacityMask = 0;
							// CfV (POD) (TODO: check what the second mask actually does)
							SPatternOutput PatternOutput = ApplyPattern( Input.UV1, GetSecondPatternDesc( Input.InstanceIndex, i ), RandomNumber, ( i + MaskOffset ), OpacityMask, PortraitEffect );

							PatternDiffuse = lerp( PatternDiffuse, PatternOutput._Diffuse, SecondColorMask[i] * OpacityMask);
							PatternNormal = lerp( PatternNormal, PatternOutput._Normal.rgb, SecondColorMask[i] * OpacityMask);
							PatternProperties = lerp( PatternProperties, PatternOutput._Properties, SecondColorMask[i] * OpacityMask);
							NormalUVChannel = lerp( NormalUVChannel, 1.0f, SecondColorMask[i] * OpacityMask);
						}
					}
				#endif

				Diffuse *= PatternDiffuse;
				Diffuse.rgb *= PatternProperties.rrr; // pattern AO

				NormalSample = PatternNormal;
				Properties = PatternProperties;
			}
			void ApplyClothFresnel( in VS_OUTPUT_PDXMESHPORTRAIT Input,in float3  CameraPosition, in float3  Normal, inout float3 Color )
			{
				float4 Mask = PdxTex2D( PatternMask, Input.UV0 );
				for( int i = 0; i < 4; ++i )
				{
					if( Mask[i] > 0.0f )
					{
						SPatternDesc Desc = GetPatternDesc( Input.InstanceIndex, i );
						float3 ViewVector = normalize( CameraPosition - Input.WorldSpacePos );
						float VdotN = saturate( dot( Normal, ViewVector ) ) + 1e-5;
						float CottonLike = pow( 1 - VdotN, Desc._InnerExp ) * Desc._InnerScale;
						float SilkLike = pow( VdotN, Desc._RimExp ) * Desc._RimScale;
						float ClothFresnel = CottonLike + SilkLike;
						Color = Color * max( 0, ClothFresnel );
					}
				}
			}
		#endif
	]]
}
