//
//  BuiltInModelManifests.swift
//  AIGoodbye
//
//  The exact files of every built-in model, pinned to the Hugging Face
//  commit the app was tested with: path, byte size, SHA-256 and the git
//  object id Hugging Face reports (used for the loader's metadata sidecar).
//
//  Hugging Face is unreachable from some networks, mainland China above
//  all, where every model download failed with a network error. ModelScope
//  (modelscope.cn) carries byte-identical copies of these repositories, so
//  the prefetcher can fall back to it. Nothing from that mirror is trusted
//  on its word: every file it serves is checked against the SHA-256 here,
//  which is Hugging Face's own fingerprint of the original file.
//
//  Generated from the Hugging Face and ModelScope APIs (every file's
//  SHA-256 matched on both). Regenerate when a built-in model changes.
//

import Foundation

nonisolated struct PinnedModelFile: Sendable, Equatable {
    let path: String
    let size: Int64
    let sha256: String
    /// The id Hugging Face reports for the file - the LFS SHA-256 for large
    /// files, the git blob hash for small ones - which is what the loader's
    /// metadata sidecar records as the etag.
    let etag: String
}

nonisolated struct PinnedModelManifest: Sendable {
    /// The Hugging Face commit these files come from.
    let commit: String
    let files: [PinnedModelFile]

    var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }
}

nonisolated enum BuiltInModelManifests {
    static func manifest(for huggingFaceId: String) -> PinnedModelManifest? {
        all[huggingFaceId]
    }

    static let all: [String: PinnedModelManifest] = [
        // The Mac models (3.6.3).
        "mlx-community/gemma-4-12B-it-4bit": PinnedModelManifest(
            commit: "73bcf09092aa277861d5a191b989b666f7f32e8f",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 17466, sha256: "36e3a42e5cf14cd0020e72d92e1fdd9970f59b82170e421f0cbe1bb42bead3f0", etag: "e61bbfe9a31db79ea1e4e557b046f895ad7899d0"),
                PinnedModelFile(path: "config.json", size: 5415, sha256: "fbc1c1cb48ed86ec98482b2d41f5a03d3991aba74b7c29a93d430761e6518a38", etag: "d70dc3961e79b7bc4f4aef8eb875d67ebd144527"),
                PinnedModelFile(path: "generation_config.json", size: 260, sha256: "a8349d9bd64cc5841297fcb5002f0fdc4749c473c8f1b10ea337f9ce4ee7014e", etag: "d09dccf1b9aee197ef72a6e88a1ceff74b842ff3"),
                PinnedModelFile(path: "model-00001-of-00002.safetensors", size: 5351756584, sha256: "0d58feed0c98a69c07317b4481aeae5ab2785f12a496ea96ab24c4842808de78", etag: "0d58feed0c98a69c07317b4481aeae5ab2785f12a496ea96ab24c4842808de78"),
                PinnedModelFile(path: "model-00002-of-00002.safetensors", size: 1389282927, sha256: "5b00a1bcb596ce6e827b4cdea6ecf2a0f35bb01306eb87c1ea4b3bcde36c7755", etag: "5b00a1bcb596ce6e827b4cdea6ecf2a0f35bb01306eb87c1ea4b3bcde36c7755"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 135329, sha256: "9ac99e7a6cf3e4d40eb8df01644fe9c04036ace94f3389df35db9d9449758516", etag: "c50946ccb1c9cbd9c5410164b0e8b7251062ac78"),
                PinnedModelFile(path: "processor_config.json", size: 868, sha256: "016a1db9c4f41ea0c61919c46855ea5e7c45c6e4ae4bfbedfb5b6bed79a2fe92", etag: "62a14d5cc4040dc144f6454faa603fc45036a1e0"),
                PinnedModelFile(path: "tokenizer.json", size: 32169626, sha256: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f", etag: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f"),
                PinnedModelFile(path: "tokenizer_config.json", size: 2719, sha256: "fc1384a911d2c9860ac07bc3ceafff20bff26695991744b7dbe5e1e4522bfa57", etag: "5c5c5b11eeb9f94ce14c6a7b058745662ae9f68a"),
            ]
        ),
        "mlx-community/gemma-4-26b-a4b-it-4bit": PinnedModelManifest(
            commit: "0d77464eeb233a2da68ebf9d7dc4edaac7db956d",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 17466, sha256: "36e3a42e5cf14cd0020e72d92e1fdd9970f59b82170e421f0cbe1bb42bead3f0", etag: "e61bbfe9a31db79ea1e4e557b046f895ad7899d0"),
                PinnedModelFile(path: "config.json", size: 12180, sha256: "419e13a27ec359654c1ce7dd06d1a87149fd07d0c8af9f770494185e62e1b2ba", etag: "9e6233a7e7174ab214c49dca84f2828a8fb504ef"),
                PinnedModelFile(path: "generation_config.json", size: 208, sha256: "d4226bbe3117d2d253ba4609720ba82c6c4ce4627a9a6ae05387c78983ac03de", etag: "e605bb4523b1462ea9d9a3810b9e3ecf7ab7b1f6"),
                PinnedModelFile(path: "model-00001-of-00003.safetensors", size: 5320218487, sha256: "683f420ee09550b8027bf0335c4202e196b37eb520b60a4bcbe8690b9e388c07", etag: "683f420ee09550b8027bf0335c4202e196b37eb520b60a4bcbe8690b9e388c07"),
                PinnedModelFile(path: "model-00002-of-00003.safetensors", size: 5363328422, sha256: "feab2873c2976fb7ed666f8462549564a29409364388e0c8f6b015729d165e15", etag: "feab2873c2976fb7ed666f8462549564a29409364388e0c8f6b015729d165e15"),
                PinnedModelFile(path: "model-00003-of-00003.safetensors", size: 4657658867, sha256: "bc607486deb1de5bc7e459932fda5c776a4f816b368feaa661bab8cfbb47e567", etag: "bc607486deb1de5bc7e459932fda5c776a4f816b368feaa661bab8cfbb47e567"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 176940, sha256: "bf198c9f5ea6462addca1966e5dd669c407537a876e82cf06db9084c5c850b13", etag: "f6f9e61c33077cc7e2ef701eff7056927a4a65e6"),
                PinnedModelFile(path: "processor_config.json", size: 1316, sha256: "de3e580aebdc98272d4c4547daffe6525fcbae18a83a0e0bcf0d7444d4ee6f37", etag: "a086fb7e04b477c291a120b0a004abb78b11c6d2"),
                PinnedModelFile(path: "tokenizer.json", size: 32169626, sha256: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f", etag: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f"),
                PinnedModelFile(path: "tokenizer_config.json", size: 2740, sha256: "080d9e1aff284e2f6043889cd05367966f7c7b80e025fbc0b06745e218158656", etag: "cf6235aee46a24bf71f251c0a4e7a0379948f7d2"),
            ]
        ),
        "mlx-community/gemma-4-31b-it-4bit": PinnedModelManifest(
            commit: "696d436c404745a59f30e4939a658162b0a9e57f",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 17466, sha256: "36e3a42e5cf14cd0020e72d92e1fdd9970f59b82170e421f0cbe1bb42bead3f0", etag: "e61bbfe9a31db79ea1e4e557b046f895ad7899d0"),
                PinnedModelFile(path: "config.json", size: 6046, sha256: "a01be3d45e0eb70ae89cef6d3e823dd44de6ec4dfc41b91dc357f97e457915c0", etag: "566583018d845727b30689c807f759507942a8f7"),
                PinnedModelFile(path: "generation_config.json", size: 208, sha256: "d4226bbe3117d2d253ba4609720ba82c6c4ce4627a9a6ae05387c78983ac03de", etag: "e605bb4523b1462ea9d9a3810b9e3ecf7ab7b1f6"),
                PinnedModelFile(path: "model-00001-of-00004.safetensors", size: 5366617512, sha256: "988e2b1fd41d93b62b8c432f52f632c43b8cb7f86df4b957db36a3cc0dab40ca", etag: "988e2b1fd41d93b62b8c432f52f632c43b8cb7f86df4b957db36a3cc0dab40ca"),
                PinnedModelFile(path: "model-00002-of-00004.safetensors", size: 5361642573, sha256: "a496a96fbd39cd11a9871f91d026013d91069dcac15f89ca861b93976f3857cf", etag: "a496a96fbd39cd11a9871f91d026013d91069dcac15f89ca861b93976f3857cf"),
                PinnedModelFile(path: "model-00003-of-00004.safetensors", size: 5367276094, sha256: "afa555ff0e1bc458c5b08aeef1f4499dce63e2bfb5d3a2aac716e47c0a5672c1", etag: "afa555ff0e1bc458c5b08aeef1f4499dce63e2bfb5d3a2aac716e47c0a5672c1"),
                PinnedModelFile(path: "model-00004-of-00004.safetensors", size: 2316480497, sha256: "b55567ae065357d047daca926e45619ec0edef994f165356111c95d4d1021587", etag: "b55567ae065357d047daca926e45619ec0edef994f165356111c95d4d1021587"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 205370, sha256: "a9ca8373aacc37ab9d7f16ff4bbb392c055e1b51b0fec6258cbfc578056c5fef", etag: "035c187fcfa63f5b387d6a5bbd2601503669532e"),
                PinnedModelFile(path: "processor_config.json", size: 1316, sha256: "de3e580aebdc98272d4c4547daffe6525fcbae18a83a0e0bcf0d7444d4ee6f37", etag: "a086fb7e04b477c291a120b0a004abb78b11c6d2"),
                PinnedModelFile(path: "tokenizer.json", size: 32169626, sha256: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f", etag: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f"),
                PinnedModelFile(path: "tokenizer_config.json", size: 2740, sha256: "080d9e1aff284e2f6043889cd05367966f7c7b80e025fbc0b06745e218158656", etag: "cf6235aee46a24bf71f251c0a4e7a0379948f7d2"),
            ]
        ),
        "mlx-community/Qwen3.8-27B-4bit": PinnedModelManifest(
            commit: "b935172e4bb5dcd0543774a34748fb92422e3027",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 8952, sha256: "c3cf9e34abf4f9e36c2d72165aa9c132d3e2a725b6c2586aaa3a8af9d7a81041", etag: "c0c686f9c38d70d179fb7b5f5aa7530bc913dda3"),
                PinnedModelFile(path: "config.json", size: 4932, sha256: "14b65a0ee06517060a6bbd979bb1a8ff54e7b304b1a1f01d54344b88b8285e85", etag: "3fb03e916f494e6745aa23df751da26f79e06470"),
                PinnedModelFile(path: "generation_config.json", size: 202, sha256: "e70c136c1b78ddc1fb0905bac8e733a4dc448d4f852a5dd75143fffc70be550e", etag: "023756cfadf88e5bf69eefeee3e172f38c448d64"),
                PinnedModelFile(path: "model-00001-of-00003.safetensors", size: 5343268662, sha256: "6cc1508e96fb5d0865dfd5753a79f4ec60651bf3e2a82844a7e8ae9c60528c0d", etag: "6cc1508e96fb5d0865dfd5753a79f4ec60651bf3e2a82844a7e8ae9c60528c0d"),
                PinnedModelFile(path: "model-00002-of-00003.safetensors", size: 5354185130, sha256: "83f2a20ca8058f486a3634a27faf99587f4cd3c156a83dee34fb99e6ac178670", etag: "83f2a20ca8058f486a3634a27faf99587f4cd3c156a83dee34fb99e6ac178670"),
                PinnedModelFile(path: "model-00003-of-00003.safetensors", size: 5357087557, sha256: "31b8c91ef899f79efaaa69e3d2c096f6e2ebeb2ff20e29222abbd9ebc79e560a", etag: "31b8c91ef899f79efaaa69e3d2c096f6e2ebeb2ff20e29222abbd9ebc79e560a"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 218281, sha256: "13b840162b4cb35c66fef7df072f7dbb4717908204364f5e5d9f9655a2758fa8", etag: "05a3a3a17368d54d2887783e96b3a8191e9655f0"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 991, sha256: "222e060084f093738ca7af4c89ef09d844e415876021325fdf7d5c6821b119d4", etag: "4bbac788e2cf449e619d7fee64f206c793a4695e"),
                PinnedModelFile(path: "tokenizer.json", size: 12809320, sha256: "0997f410c57a1f4e53b09e4be8f4a172d90edd9564368fb0847030937229b9f3", etag: "0997f410c57a1f4e53b09e4be8f4a172d90edd9564368fb0847030937229b9f3"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1165, sha256: "792fa3f0cb88b111e54ef3134c873531008c4df471d108da17903426e308aa7b", etag: "1d134cd298be1e3be25db393d93a1cefe80e3214"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3.6-27B-4bit": PinnedModelManifest(
            commit: "c000ac2c2057d94be3fa931000c31723aac53282",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7764, sha256: "e84f32a23fdda27689f868aa4a1a5621f41133e51a48d7f3efcbea2839574259", etag: "a8755d827c0a7b614c246c4060dfd58ab352a8ff"),
                PinnedModelFile(path: "config.json", size: 4573, sha256: "ede24666ac51e6d5ab948a8a1e6c72fc6effd941ba3aabb6dd942eb517c78043", etag: "ca98621b52f8215c4ec21694693871697dc69028"),
                PinnedModelFile(path: "configuration.json", size: 51, sha256: "2d4464e2ead06bc9bc718c781309ad1e7baded626d66e8dcdc8b469ba185faf0", etag: "3a6d425685de8896b2bc8b59b671e41aea1d7bf3"),
                PinnedModelFile(path: "generation_config.json", size: 202, sha256: "e70c136c1b78ddc1fb0905bac8e733a4dc448d4f852a5dd75143fffc70be550e", etag: "023756cfadf88e5bf69eefeee3e172f38c448d64"),
                PinnedModelFile(path: "model-00001-of-00003.safetensors", size: 5343268752, sha256: "2689680915661f040c50c35244d08b336def279e509e1ca11873f8dd1b0e7ce0", etag: "2689680915661f040c50c35244d08b336def279e509e1ca11873f8dd1b0e7ce0"),
                PinnedModelFile(path: "model-00002-of-00003.safetensors", size: 5354185100, sha256: "a46183727b2c5cd16613fd8395f5e9e7cc4ad679644558cc87c9406fe334463d", etag: "a46183727b2c5cd16613fd8395f5e9e7cc4ad679644558cc87c9406fe334463d"),
                PinnedModelFile(path: "model-00003-of-00003.safetensors", size: 5357087747, sha256: "ac23bf70b1f239a040921d6f93770d74176fd435dbf44e42317053d06c68d702", etag: "ac23bf70b1f239a040921d6f93770d74176fd435dbf44e42317053d06c68d702"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 218281, sha256: "13b840162b4cb35c66fef7df072f7dbb4717908204364f5e5d9f9655a2758fa8", etag: "05a3a3a17368d54d2887783e96b3a8191e9655f0"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1312, sha256: "51c5f33646392e0bf1ed3e96be02504da47406c21c6cb86925d8908d1a6c4da7", etag: "a3be3e79470d0a5befe0ba5247dfad8717d84529"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3.6-35B-A3B-4bit": PinnedModelManifest(
            commit: "38740b847e4cb78f352aba30aa41c76e08e6eb46",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7764, sha256: "e84f32a23fdda27689f868aa4a1a5621f41133e51a48d7f3efcbea2839574259", etag: "a8755d827c0a7b614c246c4060dfd58ab352a8ff"),
                PinnedModelFile(path: "config.json", size: 23591, sha256: "a822a9e48b0aafbe3144ec37d4fb067e178ed96615ce6e4420b3149893cc5767", etag: "e3a2334ebf2df216742ef3ed4b784417bfffe6fc"),
                PinnedModelFile(path: "configuration.json", size: 58, sha256: "c1b09db419119513247e9b8b912c4b9897106c9b20c6cada7e107d993c5435eb", etag: "d24dba949ee1fe70cc810e4c4709a0bddf4e06ba"),
                PinnedModelFile(path: "generation_config.json", size: 202, sha256: "e70c136c1b78ddc1fb0905bac8e733a4dc448d4f852a5dd75143fffc70be550e", etag: "023756cfadf88e5bf69eefeee3e172f38c448d64"),
                PinnedModelFile(path: "model-00001-of-00004.safetensors", size: 5288196018, sha256: "09f3e6ecb0b7af6e6a38bc8169a134c821b0924c2679b2bb8f4426ad38d032b8", etag: "09f3e6ecb0b7af6e6a38bc8169a134c821b0924c2679b2bb8f4426ad38d032b8"),
                PinnedModelFile(path: "model-00002-of-00004.safetensors", size: 5368472749, sha256: "31dcdb1c49eebdb1505bd14e3cb33f9cf900bd2546b638f2464694ae763a033f", etag: "31dcdb1c49eebdb1505bd14e3cb33f9cf900bd2546b638f2464694ae763a033f"),
                PinnedModelFile(path: "model-00003-of-00004.safetensors", size: 5368324139, sha256: "3e66de06a1f03dade16a612a368cfce4a4c9caa4efd7d28185454384082cec03", etag: "3e66de06a1f03dade16a612a368cfce4a4c9caa4efd7d28185454384082cec03"),
                PinnedModelFile(path: "model-00004-of-00004.safetensors", size: 4377211365, sha256: "a5d0cf03519c26f8b506df6b0ba60526e5c08c8cea22d0c21ce92950e58a5422", etag: "a5d0cf03519c26f8b506df6b0ba60526e5c08c8cea22d0c21ce92950e58a5422"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 215755, sha256: "0b28df60e33753a14e816d3b31577ae2c93884c58430a4a6de6ae9ea483842ea", etag: "f714d295484e01790bad8b40c2ce49323d7d2598"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1312, sha256: "51c5f33646392e0bf1ed3e96be02504da47406c21c6cb86925d8908d1a6c4da7", etag: "a3be3e79470d0a5befe0ba5247dfad8717d84529"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3.5-122B-A10B-4bit": PinnedModelManifest(
            commit: "e9c67b08899964be5fdd069bb1b4bc8907fe68f5",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7756, sha256: "a4aee8afcf2e0711942cf848899be66016f8d14a889ff9ede07bca099c28f715", etag: "a585dec894e63da457d9440ec6aa7caa16d20860"),
                PinnedModelFile(path: "config.json", size: 4063, sha256: "fc1c3921b5146143cda7a5feed445cc31c8929cc3f164f967ec6340b448086eb", etag: "37a388afaa2b23882b335a3a9561507bf1d91309"),
                PinnedModelFile(path: "generation_config.json", size: 244, sha256: "303aba891d66ab63908a7b3cc9163bcb835fdf8b9f6301c73216f3f1eb3992dd", etag: "85b45ab4f3a24f95a061c5260559471a259187cc"),
                PinnedModelFile(path: "model-00001-of-00014.safetensors", size: 5117191884, sha256: "a2e5982d8ae4087ef151c5faab112a4a1d4b511a399dd4c83390183cf9dc2bed", etag: "a2e5982d8ae4087ef151c5faab112a4a1d4b511a399dd4c83390183cf9dc2bed"),
                PinnedModelFile(path: "model-00002-of-00014.safetensors", size: 5199749275, sha256: "617d0276db85950faff4d7e8a253940addcb05137f6374d95d0a9c83e752f883", etag: "617d0276db85950faff4d7e8a253940addcb05137f6374d95d0a9c83e752f883"),
                PinnedModelFile(path: "model-00003-of-00014.safetensors", size: 5199749313, sha256: "a96a3a6e837c1f2dea15f312ed85189c1887c04b94bbf0e9bd4ce400f4514991", etag: "a96a3a6e837c1f2dea15f312ed85189c1887c04b94bbf0e9bd4ce400f4514991"),
                PinnedModelFile(path: "model-00004-of-00014.safetensors", size: 5144114566, sha256: "fb70d290b16264828109df54b627e448fefbe3477c2772a0c36bc6e8cbbdadb3", etag: "fb70d290b16264828109df54b627e448fefbe3477c2772a0c36bc6e8cbbdadb3"),
                PinnedModelFile(path: "model-00005-of-00014.safetensors", size: 5199749511, sha256: "d396eef8d4fe4911bdf6dcc0e219f60fa55922baae647929c9f2fa00d26abab6", etag: "d396eef8d4fe4911bdf6dcc0e219f60fa55922baae647929c9f2fa00d26abab6"),
                PinnedModelFile(path: "model-00006-of-00014.safetensors", size: 5199749419, sha256: "19f338fdd7ac3f9246addcb9ec387f28f129a3b36082ebb8f90de20abea10ad2", etag: "19f338fdd7ac3f9246addcb9ec387f28f129a3b36082ebb8f90de20abea10ad2"),
                PinnedModelFile(path: "model-00007-of-00014.safetensors", size: 5144114570, sha256: "ef428dd92ed6ee5a7d4e32dd8caba3919cb2963040b11e26fbeae98191e23f7f", etag: "ef428dd92ed6ee5a7d4e32dd8caba3919cb2963040b11e26fbeae98191e23f7f"),
                PinnedModelFile(path: "model-00008-of-00014.safetensors", size: 5199749483, sha256: "e7c877102c7f1e572838cce84d83890478ca45a3dd6f603d923da2bd9fc68cf5", etag: "e7c877102c7f1e572838cce84d83890478ca45a3dd6f603d923da2bd9fc68cf5"),
                PinnedModelFile(path: "model-00009-of-00014.safetensors", size: 5199749473, sha256: "4fb3c12704e6010312fd8c377ec15b0f582ca5772e61d67dd4e28c91decc56ce", etag: "4fb3c12704e6010312fd8c377ec15b0f582ca5772e61d67dd4e28c91decc56ce"),
                PinnedModelFile(path: "model-00010-of-00014.safetensors", size: 5144114588, sha256: "a1de2cfcb5c251578bde9cec23c4d02ed2c37be3de4b5a8a30f5168078aa5a07", etag: "a1de2cfcb5c251578bde9cec23c4d02ed2c37be3de4b5a8a30f5168078aa5a07"),
                PinnedModelFile(path: "model-00011-of-00014.safetensors", size: 5199749481, sha256: "b8f6fc3bdf62bad1d0db747bafff02a8c179172508bf5ed08d625690f8bac2d1", etag: "b8f6fc3bdf62bad1d0db747bafff02a8c179172508bf5ed08d625690f8bac2d1"),
                PinnedModelFile(path: "model-00012-of-00014.safetensors", size: 5199749423, sha256: "bd42762181ba345e1b092b95384d575b37fe402ad191796b6eab2d38d8b7d357", etag: "bd42762181ba345e1b092b95384d575b37fe402ad191796b6eab2d38d8b7d357"),
                PinnedModelFile(path: "model-00013-of-00014.safetensors", size: 5149742812, sha256: "e240d793b2b925df9564ff934ce2da30ba81f72c78fa1671cffe6958fc7fcbe8", etag: "e240d793b2b925df9564ff934ce2da30ba81f72c78fa1671cffe6958fc7fcbe8"),
                PinnedModelFile(path: "model-00014-of-00014.safetensors", size: 2296363141, sha256: "aeee4503d75b5d55bd65e001cb4d781bacac886529351cfa7593e9d9fb25ecb0", etag: "aeee4503d75b5d55bd65e001cb4d781bacac886529351cfa7593e9d9fb25ecb0"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 253155, sha256: "e6bbd20503bb8f43b7df32983a5711e7fb54785807c296614801d7209ab40222", etag: "fbe15d1587f48767933e52ad9c5243759df1d545"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1300, sha256: "14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", etag: "7ad6acdf4203f22b7b990e36ccc3a1fe38563d5e"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3.5-397B-A17B-4bit": PinnedModelManifest(
            commit: "39159bd8aa74f5c8446d2b2dc584f62bb51cb0d3",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7756, sha256: "a4aee8afcf2e0711942cf848899be66016f8d14a889ff9ede07bca099c28f715", etag: "a585dec894e63da457d9440ec6aa7caa16d20860"),
                PinnedModelFile(path: "config.json", size: 4442, sha256: "0108adafe92f77020f981e8ce9adef8cbbe66deef2f5b5b96c25e92514969fe9", etag: "7f1e0a67f4196f97ba48077231e89c41d830adf9"),
                PinnedModelFile(path: "generation_config.json", size: 244, sha256: "303aba891d66ab63908a7b3cc9163bcb835fdf8b9f6301c73216f3f1eb3992dd", etag: "85b45ab4f3a24f95a061c5260559471a259187cc"),
                PinnedModelFile(path: "model-00001-of-00046.safetensors", size: 5250456685, sha256: "361799676d080074e65b29ce20cae9cde05b56831c372d487ed4887b301b26a8", etag: "361799676d080074e65b29ce20cae9cde05b56831c372d487ed4887b301b26a8"),
                PinnedModelFile(path: "model-00002-of-00046.safetensors", size: 4906575065, sha256: "b032c716ed386ef8ee090c1a1915b46c3c53b3899bca3be42cbd9885d4f991e8", etag: "b032c716ed386ef8ee090c1a1915b46c3c53b3899bca3be42cbd9885d4f991e8"),
                PinnedModelFile(path: "model-00003-of-00046.safetensors", size: 4899103668, sha256: "ce73c3ca05a82486f4112e46a5fe80d965590c0527a5e6bd3b1fc2f0c95e3e5e", etag: "ce73c3ca05a82486f4112e46a5fe80d965590c0527a5e6bd3b1fc2f0c95e3e5e"),
                PinnedModelFile(path: "model-00004-of-00046.safetensors", size: 4981310204, sha256: "182b3b9461f573e73d4d27696346ca3634216234c113bf3ea7c2fda32a77fa6c", etag: "182b3b9461f573e73d4d27696346ca3634216234c113bf3ea7c2fda32a77fa6c"),
                PinnedModelFile(path: "model-00005-of-00046.safetensors", size: 4906575057, sha256: "c8452e7513c569caece2916750d6adf22bf1a8fb17c1bd7e2de72197c905098d", etag: "c8452e7513c569caece2916750d6adf22bf1a8fb17c1bd7e2de72197c905098d"),
                PinnedModelFile(path: "model-00006-of-00046.safetensors", size: 4899103678, sha256: "1647865d9f3a10eada5923056000a960c6c5c15d32b9e2fdaabfcc0498b984c7", etag: "1647865d9f3a10eada5923056000a960c6c5c15d32b9e2fdaabfcc0498b984c7"),
                PinnedModelFile(path: "model-00007-of-00046.safetensors", size: 4981310146, sha256: "32246ab4ff7a98e06ad6c0be7dde31aae0e75665fe3cc9bc8aa55bda16f0fcbd", etag: "32246ab4ff7a98e06ad6c0be7dde31aae0e75665fe3cc9bc8aa55bda16f0fcbd"),
                PinnedModelFile(path: "model-00008-of-00046.safetensors", size: 4906575110, sha256: "c9cf28f7d83015f239fdfd9a8f4570c0623a9b9eaf848d2ab174675c40302eb5", etag: "c9cf28f7d83015f239fdfd9a8f4570c0623a9b9eaf848d2ab174675c40302eb5"),
                PinnedModelFile(path: "model-00009-of-00046.safetensors", size: 4899103709, sha256: "758f63d945a298653219c151ab8e474b587db4b8db29d08f1a17aafa1e845644", etag: "758f63d945a298653219c151ab8e474b587db4b8db29d08f1a17aafa1e845644"),
                PinnedModelFile(path: "model-00010-of-00046.safetensors", size: 4981310282, sha256: "fae3b1d52e103cac7bc7ada1db8d8513d5fe9131833b832256cc0fbbae2ad596", etag: "fae3b1d52e103cac7bc7ada1db8d8513d5fe9131833b832256cc0fbbae2ad596"),
                PinnedModelFile(path: "model-00011-of-00046.safetensors", size: 4906575161, sha256: "e6cfec296e8ce24e3782a56eb5bbba256eb0e9749a06806431870654476430a6", etag: "e6cfec296e8ce24e3782a56eb5bbba256eb0e9749a06806431870654476430a6"),
                PinnedModelFile(path: "model-00012-of-00046.safetensors", size: 4899103715, sha256: "46deac6ed7bf0f54dc32a0f7168cc3a63093847f0086fb375db7fbbfcd553185", etag: "46deac6ed7bf0f54dc32a0f7168cc3a63093847f0086fb375db7fbbfcd553185"),
                PinnedModelFile(path: "model-00013-of-00046.safetensors", size: 4981310244, sha256: "727767e29695e06e7041570c070b3a89835ac7a5dcff3fc907e0722319f7bd3a", etag: "727767e29695e06e7041570c070b3a89835ac7a5dcff3fc907e0722319f7bd3a"),
                PinnedModelFile(path: "model-00014-of-00046.safetensors", size: 4906575101, sha256: "7c5b5666e91fa8424c69d85378faa92adb65d3682726f0e4c83b877bfff23544", etag: "7c5b5666e91fa8424c69d85378faa92adb65d3682726f0e4c83b877bfff23544"),
                PinnedModelFile(path: "model-00015-of-00046.safetensors", size: 4899103721, sha256: "a9b17bce9a5beb74ebede9dbe993abf2b435024fc3d63930959ccc7869553b73", etag: "a9b17bce9a5beb74ebede9dbe993abf2b435024fc3d63930959ccc7869553b73"),
                PinnedModelFile(path: "model-00016-of-00046.safetensors", size: 4981310260, sha256: "9fd2152c2bd7e1344151b3364b64fe522bd27e7e461c5f422202cb3a5da4df3c", etag: "9fd2152c2bd7e1344151b3364b64fe522bd27e7e461c5f422202cb3a5da4df3c"),
                PinnedModelFile(path: "model-00017-of-00046.safetensors", size: 4906575097, sha256: "41480b57a8f6675b750d286b80800ac56875055df06224fb6a62eb4f2497c8ed", etag: "41480b57a8f6675b750d286b80800ac56875055df06224fb6a62eb4f2497c8ed"),
                PinnedModelFile(path: "model-00018-of-00046.safetensors", size: 4899103711, sha256: "cdcebab30ff3fbfd288efeb0ac582c35c98188689e267d020e365bdc88cf729c", etag: "cdcebab30ff3fbfd288efeb0ac582c35c98188689e267d020e365bdc88cf729c"),
                PinnedModelFile(path: "model-00019-of-00046.safetensors", size: 4981310264, sha256: "6948f546257ed4b09cf53782d36d193907e8ecf22f528729c66c66cbf09f2115", etag: "6948f546257ed4b09cf53782d36d193907e8ecf22f528729c66c66cbf09f2115"),
                PinnedModelFile(path: "model-00020-of-00046.safetensors", size: 4906575149, sha256: "f727102dd2c400483f56e319425c15a7b48ceabbf60515fba7a6f68bdc90a75f", etag: "f727102dd2c400483f56e319425c15a7b48ceabbf60515fba7a6f68bdc90a75f"),
                PinnedModelFile(path: "model-00021-of-00046.safetensors", size: 4899103691, sha256: "1ce671cbba6e5a7d97513d08511269592b7f5f916375a75b4d4545b90a2c9822", etag: "1ce671cbba6e5a7d97513d08511269592b7f5f916375a75b4d4545b90a2c9822"),
                PinnedModelFile(path: "model-00022-of-00046.safetensors", size: 4981310258, sha256: "33ef1bc5e7658a63a38f8223d4adc889df80c6cfed4abe07709e1e2280f803f2", etag: "33ef1bc5e7658a63a38f8223d4adc889df80c6cfed4abe07709e1e2280f803f2"),
                PinnedModelFile(path: "model-00023-of-00046.safetensors", size: 4906575157, sha256: "ca6c64a485e6c01aab595e35e30c5e4f6e58dc27d8d959fd3185d07bb3c5444d", etag: "ca6c64a485e6c01aab595e35e30c5e4f6e58dc27d8d959fd3185d07bb3c5444d"),
                PinnedModelFile(path: "model-00024-of-00046.safetensors", size: 4899103721, sha256: "80a1f2a69d7ac8ba1d116ba9abb3627cd522b10f894170f829a750ce128b8885", etag: "80a1f2a69d7ac8ba1d116ba9abb3627cd522b10f894170f829a750ce128b8885"),
                PinnedModelFile(path: "model-00025-of-00046.safetensors", size: 4981310280, sha256: "a57048a75c863b353b02c55ed61ac408e22d935db6bc4530f2cbdf75018d504c", etag: "a57048a75c863b353b02c55ed61ac408e22d935db6bc4530f2cbdf75018d504c"),
                PinnedModelFile(path: "model-00026-of-00046.safetensors", size: 4906575149, sha256: "b0ad2519dce9ddfaa76f6a0379ba7c4f4549513fe7cd3310d94b74e0560417bf", etag: "b0ad2519dce9ddfaa76f6a0379ba7c4f4549513fe7cd3310d94b74e0560417bf"),
                PinnedModelFile(path: "model-00027-of-00046.safetensors", size: 4899103721, sha256: "407d0d0ef6d01fd5138538dd8badbcc59f13c3261277d75a12cb4185acc9c613", etag: "407d0d0ef6d01fd5138538dd8badbcc59f13c3261277d75a12cb4185acc9c613"),
                PinnedModelFile(path: "model-00028-of-00046.safetensors", size: 4981310254, sha256: "5bb4c6166f10203a29e309c9473b8d8a1929007ffc754770cdaec6fc6c9c5f7c", etag: "5bb4c6166f10203a29e309c9473b8d8a1929007ffc754770cdaec6fc6c9c5f7c"),
                PinnedModelFile(path: "model-00029-of-00046.safetensors", size: 4906575153, sha256: "124c156fa19aeca7f721a88fc894b1bc7d36bf2f03c026c5698c0b76d947af06", etag: "124c156fa19aeca7f721a88fc894b1bc7d36bf2f03c026c5698c0b76d947af06"),
                PinnedModelFile(path: "model-00030-of-00046.safetensors", size: 4899103705, sha256: "562544a4d7d6203b1c0fe24aac470767f4564ba1399424d679be2af46bc00e6a", etag: "562544a4d7d6203b1c0fe24aac470767f4564ba1399424d679be2af46bc00e6a"),
                PinnedModelFile(path: "model-00031-of-00046.safetensors", size: 4981310254, sha256: "1b785e123019df25ff40009f2fb308d53307fd830765238003284f356e6ca387", etag: "1b785e123019df25ff40009f2fb308d53307fd830765238003284f356e6ca387"),
                PinnedModelFile(path: "model-00032-of-00046.safetensors", size: 4906575089, sha256: "d6a09d9ad648fbb2ef4db5ef090a4bff11c5dd188920868d721514fd1e07f1ed", etag: "d6a09d9ad648fbb2ef4db5ef090a4bff11c5dd188920868d721514fd1e07f1ed"),
                PinnedModelFile(path: "model-00033-of-00046.safetensors", size: 4899103717, sha256: "d8dca928a363a3e8e763ab11e622b59f09a940f44cc537d600a267403a9b8084", etag: "d8dca928a363a3e8e763ab11e622b59f09a940f44cc537d600a267403a9b8084"),
                PinnedModelFile(path: "model-00034-of-00046.safetensors", size: 4981310234, sha256: "90642ea0d7b03c10083682eefd2341b2d8b3630e845befe7e1344f0734cef0dd", etag: "90642ea0d7b03c10083682eefd2341b2d8b3630e845befe7e1344f0734cef0dd"),
                PinnedModelFile(path: "model-00035-of-00046.safetensors", size: 4906575135, sha256: "4ca3580b7cf5fe11f3b18b1a0e1305493bee6a00a17b96dfbb53481a2c5017ea", etag: "4ca3580b7cf5fe11f3b18b1a0e1305493bee6a00a17b96dfbb53481a2c5017ea"),
                PinnedModelFile(path: "model-00036-of-00046.safetensors", size: 4899103651, sha256: "b08ef8225099efef7015208279301e0bc3613f524ff86177d22e320089036723", etag: "b08ef8225099efef7015208279301e0bc3613f524ff86177d22e320089036723"),
                PinnedModelFile(path: "model-00037-of-00046.safetensors", size: 4981310256, sha256: "f2e70e7e4e1c66adcf3982307dee354852331eb80416207a65d64c986bde9a66", etag: "f2e70e7e4e1c66adcf3982307dee354852331eb80416207a65d64c986bde9a66"),
                PinnedModelFile(path: "model-00038-of-00046.safetensors", size: 4906575077, sha256: "e1e2af6748394a0acee2c750cf8bcc88970014f3f9fa14bc891edb1c931fc4d2", etag: "e1e2af6748394a0acee2c750cf8bcc88970014f3f9fa14bc891edb1c931fc4d2"),
                PinnedModelFile(path: "model-00039-of-00046.safetensors", size: 4899103717, sha256: "c58e1f29f2cb616a312f2bb05b9a6d6ca2da2ea953a6fd2228e7af5f0a0cfb6b", etag: "c58e1f29f2cb616a312f2bb05b9a6d6ca2da2ea953a6fd2228e7af5f0a0cfb6b"),
                PinnedModelFile(path: "model-00040-of-00046.safetensors", size: 4981310288, sha256: "02422272717572c7ce2c1eb4513103e9e688f2c8da52838f464d3f2a4c39eac9", etag: "02422272717572c7ce2c1eb4513103e9e688f2c8da52838f464d3f2a4c39eac9"),
                PinnedModelFile(path: "model-00041-of-00046.safetensors", size: 4906575095, sha256: "be64e70bdb7e383cae9a523b077127ab70098a697262498dc66f7cc7d4fc6017", etag: "be64e70bdb7e383cae9a523b077127ab70098a697262498dc66f7cc7d4fc6017"),
                PinnedModelFile(path: "model-00042-of-00046.safetensors", size: 4899103717, sha256: "5083ca46270bf3ced3a025f47f9c11dccb7cd20a37890fb81e08f9d14f55c71d", etag: "5083ca46270bf3ced3a025f47f9c11dccb7cd20a37890fb81e08f9d14f55c71d"),
                PinnedModelFile(path: "model-00043-of-00046.safetensors", size: 4981310246, sha256: "46cd310c0b15a95477097fe9943a66c5f3f26b629d215dad9e79b64eeeebdf5a", etag: "46cd310c0b15a95477097fe9943a66c5f3f26b629d215dad9e79b64eeeebdf5a"),
                PinnedModelFile(path: "model-00044-of-00046.safetensors", size: 4906575157, sha256: "655e1157645305f0dd81ae64e55ee33cc387ead90c0f3a565011301318203bd0", etag: "655e1157645305f0dd81ae64e55ee33cc387ead90c0f3a565011301318203bd0"),
                PinnedModelFile(path: "model-00045-of-00046.safetensors", size: 4899103721, sha256: "e78b2adc5bcca197eef3b96fdcb126f52c14d26e68ee9b994cf0e320329aaeaa", etag: "e78b2adc5bcca197eef3b96fdcb126f52c14d26e68ee9b994cf0e320329aaeaa"),
                PinnedModelFile(path: "model-00046-of-00046.safetensors", size: 1787179741, sha256: "0a008c67647f5487518fa7148905fbe2b4536c37c000fece03b322732daaa0ec", etag: "0a008c67647f5487518fa7148905fbe2b4536c37c000fece03b322732daaa0ec"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 309256, sha256: "d4bced56983f94bbac0c7395d435b6b85733628993a3b902833db0ba94c0ba9f", etag: "ea92e958c1442fb65a97a2030f0248a832eac21f"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1300, sha256: "14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", etag: "7ad6acdf4203f22b7b990e36ccc3a1fe38563d5e"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3-VL-2B-Instruct-4bit": PinnedModelManifest(
            commit: "9c4f5209e57b31f4b9dfba735de3fb983739c9cc",
            files: [
                PinnedModelFile(path: "added_tokens.json", size: 707, sha256: "c0284b582e14987fbd3d5a2cb2bd139084371ed9acbae488829a1c900833c680", etag: "b54f9135e44c1e81047e8d05cb027af8bc039eed"),
                PinnedModelFile(path: "chat_template.jinja", size: 5292, sha256: "3636d0f0bd6bef02654cdffdc447b79cb2cef8ab02cc75267345946291a489e4", etag: "124386803f142761528f710e77ae483f5f8c4fc4"),
                PinnedModelFile(path: "chat_template.json", size: 5502, sha256: "6f8a6a55027e3da5160105556cda5dd69f6423f1c32645f6730d32de7773d0c4", etag: "e49e75bdda104c8de941eb20e0b3765184fb27bc"),
                PinnedModelFile(path: "config.json", size: 7137, sha256: "6e992843f82cbaf02e8eae2f1c803f8a56f70951fa8a1f30fc1bf8d9ec2d7ec3", etag: "6ee5e6230af083a079913fa2f5272200990f1f0e"),
                PinnedModelFile(path: "generation_config.json", size: 269, sha256: "1e241830b48b397cb0900101421df5450baddc7adf01e5fc86b5615865f3bae4", etag: "7bb37933d2d86e4ceaabcc6540be989658f238e9"),
                PinnedModelFile(path: "model.safetensors", size: 1782040921, sha256: "4750d95a2162829e127a94e83ac350d498d02070aab216c4687da48804a06ffb", etag: "4750d95a2162829e127a94e83ac350d498d02070aab216c4687da48804a06ffb"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 82780, sha256: "30ba24b1c93436450f2e202de402058ecea7417cf66785d4c73e52d1575e6d97", etag: "bfcea108a637b20f7565603b5ec17227a7a4a6c4"),
                PinnedModelFile(path: "preprocessor_config.json", size: 782, sha256: "93585062a80db5e8ca038efc7726a3e6411d9db948472d81d63c6303993be8c5", etag: "2fa6553554f69b4e3a6b742a75264ff9dff90ad0"),
                PinnedModelFile(path: "special_tokens_map.json", size: 613, sha256: "76862e765266b85aa9459767e33cbaf13970f327a0e88d1c65846c2ddd3a1ecd", etag: "ac23c0aaa2434523c494330aeb79c58395378103"),
                PinnedModelFile(path: "tokenizer.json", size: 11422654, sha256: "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4", etag: "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 5445, sha256: "81ec7bb9530159b326c0bef1d0b6c33d392090524014ea3f0123a3c1eb9c2af5", etag: "fec7f182135c384a08ea2fc9635566ca79c45afc"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 817, sha256: "59c5c9eb52182eb14c06ffb10ca9effd29adce5f238a95de23ca14a38dbd2cb1", etag: "e32b1d90356f74457edbfca27aa1e121dab7cdc7"),
                PinnedModelFile(path: "vocab.json", size: 2776833, sha256: "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910", etag: "4783fe10ac3adce15ac8f358ef5462739852c569"),
            ]
        ),
        "mlx-community/Qwen3-VL-8B-Instruct-4bit": PinnedModelManifest(
            commit: "defcdea7cc7a4b0858fea563cbbce171d328e457",
            files: [
                PinnedModelFile(path: "added_tokens.json", size: 707, sha256: "c0284b582e14987fbd3d5a2cb2bd139084371ed9acbae488829a1c900833c680", etag: "b54f9135e44c1e81047e8d05cb027af8bc039eed"),
                PinnedModelFile(path: "chat_template.jinja", size: 5292, sha256: "3636d0f0bd6bef02654cdffdc447b79cb2cef8ab02cc75267345946291a489e4", etag: "124386803f142761528f710e77ae483f5f8c4fc4"),
                PinnedModelFile(path: "chat_template.json", size: 5499, sha256: "5c72a170d2a4a1a3bc5adad2e689ae28138a9700e5b8c96c0266331e86c0acce", etag: "1081bacf1af7c7c6de4a585ce02cd0fd34e382da"),
                PinnedModelFile(path: "config.json", size: 7140, sha256: "cb750ae5688f3df07b110381d3dd54a7f2bfa9ec5175ae11e41305b516f3059a", etag: "58c3644a49cfca24347064001e5de92b7129a579"),
                PinnedModelFile(path: "generation_config.json", size: 269, sha256: "8469742d1fce0de951c8909b26a2c0c0d8490837ce476efb114da9e0cefc4d44", etag: "e116347d7ef42621c7a5957f82c015c38d939c1f"),
                PinnedModelFile(path: "model-00001-of-00002.safetensors", size: 5353972197, sha256: "7c637158b2203e321d83596d3661f33b7b98a72beddfaaaa0eddc512acbdd1fb", etag: "7c637158b2203e321d83596d3661f33b7b98a72beddfaaaa0eddc512acbdd1fb"),
                PinnedModelFile(path: "model-00002-of-00002.safetensors", size: 406693049, sha256: "77190cd1dcf244522869bf923558340112b26d7db2ef3692f88407dd9b33c25d", etag: "77190cd1dcf244522869bf923558340112b26d7db2ef3692f88407dd9b33c25d"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 67759, sha256: "520b2e05079402e9468a8701d03d1154d14b2599593afb6effa7fb60c1bff070", etag: "5857ec62530eb589b1876034dd5386f1d98131a6"),
                PinnedModelFile(path: "preprocessor_config.json", size: 782, sha256: "93585062a80db5e8ca038efc7726a3e6411d9db948472d81d63c6303993be8c5", etag: "2fa6553554f69b4e3a6b742a75264ff9dff90ad0"),
                PinnedModelFile(path: "special_tokens_map.json", size: 613, sha256: "76862e765266b85aa9459767e33cbaf13970f327a0e88d1c65846c2ddd3a1ecd", etag: "ac23c0aaa2434523c494330aeb79c58395378103"),
                PinnedModelFile(path: "tokenizer.json", size: 11422654, sha256: "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4", etag: "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 5445, sha256: "81ec7bb9530159b326c0bef1d0b6c33d392090524014ea3f0123a3c1eb9c2af5", etag: "fec7f182135c384a08ea2fc9635566ca79c45afc"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 817, sha256: "59c5c9eb52182eb14c06ffb10ca9effd29adce5f238a95de23ca14a38dbd2cb1", etag: "e32b1d90356f74457edbfca27aa1e121dab7cdc7"),
                PinnedModelFile(path: "vocab.json", size: 2776833, sha256: "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910", etag: "4783fe10ac3adce15ac8f358ef5462739852c569"),
            ]
        ),
        "mlx-community/SmolVLM2-500M-Video-Instruct-mlx": PinnedModelManifest(
            commit: "fa57db46815177fbdfd65cc85a2b3416a8332268",
            files: [
                PinnedModelFile(path: "added_tokens.json", size: 4739, sha256: "74135b8664b56088c0006f1c8e848d79a8eba003411f72ebf1dc2ee96227be3a", etag: "71dc811700b6aa9274d3697ee7d4fb2d5375e766"),
                PinnedModelFile(path: "chat_template.json", size: 430, sha256: "b585e3598909a5687f9f9d738d35223724dedef256b9b274e1cbfb32b13c74bf", etag: "1d342e4f070c962a14ba4ece4e06212bc70d8e36"),
                PinnedModelFile(path: "config.json", size: 10200, sha256: "36159a671d8834df337219b588c03a1dde01e4b472f1e305746e837aaf75ec5d", etag: "11859dc2e0037e29f2d3d824220ec2ce9e87b261"),
                PinnedModelFile(path: "model.safetensors", size: 1015023993, sha256: "a9839c8f79ecc93e54a00dc73cc0e68ba477debcd065d50c1c289fbb1075f981", etag: "a9839c8f79ecc93e54a00dc73cc0e68ba477debcd065d50c1c289fbb1075f981"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 39556, sha256: "87dd860d59f2e9818f09bc6a844c22d5aa65d2a226656d89749952b12df4db38", etag: "1923836dbcb85653932c902189e7ebc68f57ef32"),
                PinnedModelFile(path: "preprocessor_config.json", size: 599, sha256: "149e315d9410368e5491455bb06e0f763426e9e56cca731c13b24404a29b6374", etag: "bf7669a38692ad141d333db3be18bd55cb6e2c59"),
                PinnedModelFile(path: "processor_config.json", size: 67, sha256: "f3ad45028447b3562b4752be0d5916d6806c1ef589091a469608dcf0faa1737c", etag: "83df8c48da1f41e1a9129a4bc2aba000eb2b529f"),
                PinnedModelFile(path: "special_tokens_map.json", size: 868, sha256: "2dfea2a426162316ff1567c82bc6d36d9690cd9f90455f075c77daca78b45c60", etag: "2b5aee28d56c0e9d89ff6bc70818fba986a90ca9"),
                PinnedModelFile(path: "tokenizer.json", size: 3548256, sha256: "5ece781dc8d2b2f3e2f289ca0ae50b17cfc27dd27bfe7971bb8241e0b964331a", etag: "a4005d1cf3170a31600a5c96f95768166cbc2b28"),
                PinnedModelFile(path: "tokenizer_config.json", size: 28626, sha256: "dd9ce2ab89a3dd881bd9378f1a79b943a064b9275a7e1706d5b7b47b68977913", etag: "e4042a1126290fdb96ece2a4ad8dd7108c5de484"),
                PinnedModelFile(path: "vocab.json", size: 800662, sha256: "82b84012e3add4d01d12ba14442026e49b8cbbaead1f79ecf3d919784f82dc79", etag: "0ad5ecc2035b7031b88afb544ee95e2d49baa484"),
            ]
        ),
        "mlx-community/Qwen2-VL-2B-Instruct-4bit": PinnedModelManifest(
            commit: "01af461cdb9574acc09084a0ef94e216e142b085",
            files: [
                PinnedModelFile(path: "added_tokens.json", size: 392, sha256: "7fa54985b58718a8fdb4f4d97484c4bd908db114847675e4bf3afe3e1d5d7bd4", etag: "caa81304af029feb531f1fe80a096dc539ea0153"),
                PinnedModelFile(path: "chat_template.json", size: 1049, sha256: "94174d7176c52a7192f96fc34eb2cf23c7c2059d63cdbfadca1586ba89731fb7", etag: "13303be6f396b038cf397b34a8096819d403836b"),
                PinnedModelFile(path: "config.json", size: 1408, sha256: "3c6bdaacede67a811e0e122def203d9465301416a3df11835a2f238e1f349b9e", etag: "2c55e43b343cfd774e7a72e4407813aae80d9292"),
                PinnedModelFile(path: "model.safetensors", size: 1245868907, sha256: "3534d3dcfaacd0cd00e935469bc34b6d692b2ba0749c5d9ee422f3f2175cf992", etag: "3534d3dcfaacd0cd00e935469bc34b6d692b2ba0749c5d9ee422f3f2175cf992"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 107605, sha256: "ddc9492d4ec6dc9031d4f96050be9a233a451a3a0c07720fbbffc0b950e69669", etag: "0aa857ff7d8c7934412e16babf3debe92e7c1d02"),
                PinnedModelFile(path: "preprocessor_config.json", size: 499, sha256: "56fd296c1d6dc1ae216c84b39b10381784a02ff42db425dbf02683b42a7e3f65", etag: "e8abd23b3ec5289bb1b8e809e1f4b1ac6a30b909"),
                PinnedModelFile(path: "special_tokens_map.json", size: 613, sha256: "76862e765266b85aa9459767e33cbaf13970f327a0e88d1c65846c2ddd3a1ecd", etag: "ac23c0aaa2434523c494330aeb79c58395378103"),
                PinnedModelFile(path: "tokenizer.json", size: 11420371, sha256: "091aa7594dc2fcfbfa06b9e3c22a5f0562ac14f30375c13af7309407a0e67b8a", etag: "091aa7594dc2fcfbfa06b9e3c22a5f0562ac14f30375c13af7309407a0e67b8a"),
                PinnedModelFile(path: "tokenizer_config.json", size: 4297, sha256: "eb3c5a310899d7d65feec0dee4dff9067d7bc4ad2a17e2005bc9163f1ace0531", etag: "6287abf187a01a1ad531bdc60bacfe972d51254e"),
                PinnedModelFile(path: "vocab.json", size: 2776833, sha256: "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910", etag: "4783fe10ac3adce15ac8f358ef5462739852c569"),
            ]
        ),
        "mlx-community/Qwen3.5-0.8B-4bit": PinnedModelManifest(
            commit: "da28692b5f139cb0ec58a356b437486b7dac7462",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7755, sha256: "273d8e0e683b885071fb17e08d71e5f2a5ddfb5309756181681de4f5a1822d80", etag: "0ef09f214eaa6d9bca297988afc1454b5827b2c7"),
                PinnedModelFile(path: "config.json", size: 3112, sha256: "ba7770da23eae5ebd6827571f086e331956b33f4442a9e876fb4aa10969a6772", etag: "f2a232ff3224989be3b1a4db407475dbef3247f6"),
                PinnedModelFile(path: "model.safetensors", size: 625229487, sha256: "f5a0d9dd3efa73510542a8023d610ff26be2b4b020d181cfc4bedaa1fcc5dd9e", etag: "f5a0d9dd3efa73510542a8023d610ff26be2b4b020d181cfc4bedaa1fcc5dd9e"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 71473, sha256: "6e48f2fa5d6f033a6d77bf833abfa9698ca24d1715ecea4c67447bcfaee44650", etag: "e9a7b6207ef38295c02bbdb5e5e98a27161a4a51"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1300, sha256: "14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", etag: "7ad6acdf4203f22b7b990e36ccc3a1fe38563d5e"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3.5-2B-4bit": PinnedModelManifest(
            commit: "674aaa7240b91e8012fcad5d791b7dfe5ba90207",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7755, sha256: "273d8e0e683b885071fb17e08d71e5f2a5ddfb5309756181681de4f5a1822d80", etag: "0ef09f214eaa6d9bca297988afc1454b5827b2c7"),
                PinnedModelFile(path: "config.json", size: 3113, sha256: "beb7fc5a6e0405fe332821cf1a8ef7b69bb390a8c8933171647de5579debf949", etag: "6d901903a287e72c3677c1f8242a9f30c39dd117"),
                PinnedModelFile(path: "model.safetensors", size: 1722271785, sha256: "713fe7e5d3c3965f7106b0d0ee17615f7869c23c8d327996df8c1196fbcf07d5", etag: "713fe7e5d3c3965f7106b0d0ee17615f7869c23c8d327996df8c1196fbcf07d5"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 81722, sha256: "8294c05cca7d53a6c33e3db2b379539bd296d054e0b689711b16b6ac93c7e49d", etag: "2d9ef9d4c10685ab801a5d2011821d700b688d5f"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1300, sha256: "14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", etag: "7ad6acdf4203f22b7b990e36ccc3a1fe38563d5e"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3.5-4B-4bit": PinnedModelManifest(
            commit: "0e7ffd5c629ef7719d4cbc04069232580bfa9d9c",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7756, sha256: "a4aee8afcf2e0711942cf848899be66016f8d14a889ff9ede07bca099c28f715", etag: "a585dec894e63da457d9440ec6aa7caa16d20860"),
                PinnedModelFile(path: "config.json", size: 3366, sha256: "f3efc81b2ea8d96a45301037d3ccccbcccdef44a961845c87f286aaddbc6eaaa", etag: "cb3e1a878a5c4a0505e0c9967da45820b2ca6bd3"),
                PinnedModelFile(path: "model.safetensors", size: 3034300695, sha256: "5fb9acd0246866381cf8c5c354c6db1019f6498eec4ccb4f5edcc71ffeacb2db", etag: "5fb9acd0246866381cf8c5c354c6db1019f6498eec4ccb4f5edcc71ffeacb2db"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 101944, sha256: "52e534c41f7b97708329c85f762e5882bf48bd5955a422c6ae74eba321e6048a", etag: "40196ba58595ef9b3fad25a8a6daf3288b953c19"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1300, sha256: "14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", etag: "7ad6acdf4203f22b7b990e36ccc3a1fe38563d5e"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/Qwen3.5-9B-4bit": PinnedModelManifest(
            commit: "8b2b98c00a6b4d291155e4890773ca8f769aee53",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7756, sha256: "a4aee8afcf2e0711942cf848899be66016f8d14a889ff9ede07bca099c28f715", etag: "a585dec894e63da457d9440ec6aa7caa16d20860"),
                PinnedModelFile(path: "config.json", size: 3331, sha256: "a96942cb6a8a1d3f1d17514d81a1925d04362a6a3233b389d13012211baaa9f8", etag: "0435ae3f4b3c8b907f7359a2f8f7150d316f3435"),
                PinnedModelFile(path: "model-00001-of-00002.safetensors", size: 5349771222, sha256: "a68b87558c6ef43f74c2bd63ce7e9092ceddc3101f3def0030774bae5f42aadd", etag: "a68b87558c6ef43f74c2bd63ce7e9092ceddc3101f3def0030774bae5f42aadd"),
                PinnedModelFile(path: "model-00002-of-00002.safetensors", size: 600449850, sha256: "b0a770bf8469c7f3f18756a0e0283f1c1174344a83e059a4e483f6af4907352d", etag: "b0a770bf8469c7f3f18756a0e0283f1c1174344a83e059a4e483f6af4907352d"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 123592, sha256: "dd023913fb87cfdae27fb11dcf695117c925833796ccac3c64117d6652d8ff1e", etag: "d366fa524ccd8f4ed93a67c7857597dc56172b92"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1300, sha256: "14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", etag: "7ad6acdf4203f22b7b990e36ccc3a1fe38563d5e"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
        "mlx-community/gemma-4-e2b-it-4bit": PinnedModelManifest(
            commit: "238767527555cb75a05732a84dff5d6ba0dd6809",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 17336, sha256: "2f1b4d75d067bae3fe44e676721c7f077d243bc007156cb9c2f8b5836613d082", etag: "c19999a347da729cf62806a8ddb7eb8e315223b5"),
                PinnedModelFile(path: "config.json", size: 6395, sha256: "6397cb6eca41b911d1dcab74e17941351057bd759284052a2331918ff6f9246c", etag: "1f8a26de63cd505f2fb5c98ad3f08f3e7f47a9de"),
                PinnedModelFile(path: "generation_config.json", size: 208, sha256: "d4226bbe3117d2d253ba4609720ba82c6c4ce4627a9a6ae05387c78983ac03de", etag: "e605bb4523b1462ea9d9a3810b9e3ecf7ab7b1f6"),
                PinnedModelFile(path: "model.safetensors", size: 3550670554, sha256: "038e39a37a7667373d2c3991375446b10c96ae1d717a68674870343db376b76e", etag: "038e39a37a7667373d2c3991375446b10c96ae1d717a68674870343db376b76e"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 218323, sha256: "edb157dbf495e23f37377af4a628a9ad13c4ee7937f93ccb36ec9e9a19940f16", etag: "b145d4f0cf82ffc8c1f9bef70da4b4083646382d"),
                PinnedModelFile(path: "processor_config.json", size: 1316, sha256: "de3e580aebdc98272d4c4547daffe6525fcbae18a83a0e0bcf0d7444d4ee6f37", etag: "a086fb7e04b477c291a120b0a004abb78b11c6d2"),
                PinnedModelFile(path: "tokenizer.json", size: 32169626, sha256: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f", etag: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f"),
                PinnedModelFile(path: "tokenizer_config.json", size: 2740, sha256: "080d9e1aff284e2f6043889cd05367966f7c7b80e025fbc0b06745e218158656", etag: "cf6235aee46a24bf71f251c0a4e7a0379948f7d2"),
            ]
        ),
        "mlx-community/gemma-4-e4b-it-4bit": PinnedModelManifest(
            commit: "475b9088d29754a3379866cf5aeb6b41acd313c2",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 17336, sha256: "2f1b4d75d067bae3fe44e676721c7f077d243bc007156cb9c2f8b5836613d082", etag: "c19999a347da729cf62806a8ddb7eb8e315223b5"),
                PinnedModelFile(path: "config.json", size: 6628, sha256: "780ccb3a514a5f1ced161d383f948fc22eca9b84b752ca19494f625bd9bad7a6", etag: "4ee08502c4f98810dd43800ec849bd69f94adc98"),
                PinnedModelFile(path: "generation_config.json", size: 208, sha256: "d4226bbe3117d2d253ba4609720ba82c6c4ce4627a9a6ae05387c78983ac03de", etag: "e605bb4523b1462ea9d9a3810b9e3ecf7ab7b1f6"),
                PinnedModelFile(path: "model.safetensors", size: 5146800534, sha256: "932b8271fc3fe65adcc78b96c10c6268bbfb13e8f67d1358727c0d6ee97e1eff", etag: "932b8271fc3fe65adcc78b96c10c6268bbfb13e8f67d1358727c0d6ee97e1eff"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 240961, sha256: "f8accac59ee7efe87e0c298c854610b262c3cadd477407503147c71209ff0093", etag: "c03ce5f7086b735345038501f731634de064493b"),
                PinnedModelFile(path: "processor_config.json", size: 1316, sha256: "de3e580aebdc98272d4c4547daffe6525fcbae18a83a0e0bcf0d7444d4ee6f37", etag: "a086fb7e04b477c291a120b0a004abb78b11c6d2"),
                PinnedModelFile(path: "tokenizer.json", size: 32169626, sha256: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f", etag: "cc8d3a0ce36466ccc1278bf987df5f71db1719b9ca6b4118264f45cb627bfe0f"),
                PinnedModelFile(path: "tokenizer_config.json", size: 2740, sha256: "080d9e1aff284e2f6043889cd05367966f7c7b80e025fbc0b06745e218158656", etag: "cf6235aee46a24bf71f251c0a4e7a0379948f7d2"),
            ]
        ),
        "mlx-community/Qwen3.5-0.8B-8bit": PinnedModelManifest(
            commit: "87e768fbfa03994095f3d14527c80c5ae70c5758",
            files: [
                PinnedModelFile(path: "chat_template.jinja", size: 7755, sha256: "273d8e0e683b885071fb17e08d71e5f2a5ddfb5309756181681de4f5a1822d80", etag: "0ef09f214eaa6d9bca297988afc1454b5827b2c7"),
                PinnedModelFile(path: "config.json", size: 3112, sha256: "be287fbd6f3549b1ca08a61d69833e48f72d884a0957084f4cbc7b5e3eac23db", etag: "9bb95955e9161e75b13366fc2e367934f87c108e"),
                PinnedModelFile(path: "model.safetensors", size: 1001176958, sha256: "9a887c5731520e33bbd324378ecb7b560c1f750af16a6dc28229d500304e656c", etag: "9a887c5731520e33bbd324378ecb7b560c1f750af16a6dc28229d500304e656c"),
                PinnedModelFile(path: "model.safetensors.index.json", size: 71474, sha256: "46e263363b4a4ad4e450ac06024ab804d8686149690a955f68397fcc6483f5e9", etag: "f75d94dbe4b9fe6b0366e825b79ac5a3c676e613"),
                PinnedModelFile(path: "preprocessor_config.json", size: 390, sha256: "27225450ac9c6529872ee1924fcb0962ff5634834f817040f444118116f4e516", etag: "2ea84a437d448ff71b08df68fdd949d5cc4ebb64"),
                PinnedModelFile(path: "processor_config.json", size: 1300, sha256: "14932921ca485d458a04dafd8069fbb0a4505622a48208d19ed247115801385b", etag: "7ad6acdf4203f22b7b990e36ccc3a1fe38563d5e"),
                PinnedModelFile(path: "tokenizer.json", size: 19989343, sha256: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4", etag: "87a7830d63fcf43bf241c3c5242e96e62dd3fdc29224ca26fed8ea333db72de4"),
                PinnedModelFile(path: "tokenizer_config.json", size: 1139, sha256: "e98f1901ac6f0adff67b1d540bfa0c36ac1a0cf59eb72ed78146ef89aafa1182", etag: "a068e2468cff426a9b105006e74e044030a6faf4"),
                PinnedModelFile(path: "video_preprocessor_config.json", size: 385, sha256: "7768af27c1fafa9cc9011c1dc20067e03f8915e03b63504550e11d5066986d13", etag: "3ba673a5ad7d4d13f54155ecd38b2a94a6dac8fe"),
                PinnedModelFile(path: "vocab.json", size: 6722759, sha256: "ce99b4cb2983d118806ce0a8b777a35b093e2000a503ebde25853284c9dfa003", etag: "0aa0ce0658d60ac4a5d609f4eadb0e8e43514176"),
            ]
        ),
    ]
}
