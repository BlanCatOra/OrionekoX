# 训练自己的 BGE 向量模型

适用于中文语义检索。模型使用 `bge-small-zh-v1.5` 的分词器和句向量结构。可以在本地 PyTorch 环境或云端 GPU 训练，随后在 Ox 中使用可离线推理的模型包。

## 准备样本

在「记忆系统 → 向量模型 → 导出训练样本」选择一个 Agent 的记忆。每条样本填写常用问法，选一个能回答它的正文片段。可以加一个意思接近但回答不同的片段。逐条添加后打开「预览 JSONL」，核对最终文本并保存。

训练文件每行有 `anchor` 和 `positive`。带易混淆片段的行额外有 `negative`。

```json
{"anchor":"演出当天穿什么？","positive":"合奏演出统一穿白色外套。","negative":"周末排练需要带蓝色水杯。"}
```

为评测另留一组问题、正文和对应关系。可以按来源或时间划分，让同一条记忆的改写落在同一组。

## 训练和量化

在火山引擎机器学习平台的「模型训练 → 自定义训练」选择单机任务和 PyTorch 镜像，把样本与脚本放到你选定的存储。设置任务入口，下载产物目录。并行任务有自己的输入和产物路径。[单机训练任务](https://docs.volcengine.com/docs/ml-platform/single-node-distributed-training-task?lang=zh)

使用阿里云 PAI 时，在分布式训练 DLC 创建单机 PyTorch 任务。挂载存有样本的 OSS 数据集，配置可写的产物目录，在启动命令中传入对应的挂载路径。训练结束后下载权重和分词器，按本文步骤量化和打包。[PAI 单机 PyTorch 任务](https://help.aliyun.com/zh/pai/submit-a-standalone-training-job-that-uses-pytorch)

在训练环境安装依赖。

```sh
python -m pip install 'sentence-transformers[train,onnx]' onnx
```

将以下代码保存为 `train_embeddings.py`。参数依次是训练文件和产物目录。有无 `negative` 的行使用不同的批次，统一用检索对比损失训练。[Sentence Transformers 多数据集训练](https://www.sbert.net/docs/sentence_transformer/training_overview.html#multi-dataset-training)

```python
import json
from pathlib import Path
import sys

from datasets import Dataset, DatasetDict
from sentence_transformers import (
    SentenceTransformer,
    SentenceTransformerTrainer,
    SentenceTransformerTrainingArguments,
)
from sentence_transformers.sentence_transformer.losses import MultipleNegativesRankingLoss
from sentence_transformers.sentence_transformer.training_args import BatchSamplers

samples, output = map(Path, sys.argv[1:])
prefix = "为这个句子生成表示以用于检索相关文章："
groups = {"pairs": [], "triplets": []}
with samples.open(encoding="utf-8") as stream:
    for line in stream:
        row = json.loads(line)
        example = {"anchor": prefix + row["anchor"], "positive": row["positive"]}
        if "negative" in row:
            example["negative"] = row["negative"]
            groups["triplets"].append(example)
        else:
            groups["pairs"].append(example)

data = DatasetDict({name: Dataset.from_list(rows) for name, rows in groups.items() if rows})
model = SentenceTransformer(
    "BAAI/bge-small-zh-v1.5",
    revision="7999e1d3359715c523056ef9478215996d62a620",
)
model.max_seq_length = 512
settings = SentenceTransformerTrainingArguments(
    output_dir=str(output.with_name(output.name + "-checkpoints")),
    num_train_epochs=1,
    per_device_train_batch_size=8,
    learning_rate=2e-5,
    batch_sampler=BatchSamplers.NO_DUPLICATES,
    report_to="none",
    seed=42,
)
trainer = SentenceTransformerTrainer(
    model=model,
    args=settings,
    train_dataset=data,
    loss=MultipleNegativesRankingLoss(model),
)
trainer.train()
model.save_pretrained(str(output))
```

```sh
python train_embeddings.py orionekox-memory-training.jsonl trained-model
```

用预留的评测集对照基座模型和训练模型，记录召回命中、排序和无答案误召。查询用上面的同一条前缀，正文保留原样。可用 `InformationRetrievalEvaluator` 计算 Recall@6 和 MRR@10。[评测接口](https://www.sbert.net/docs/package_reference/sentence_transformer/evaluation.html)

将训练后的模型转换为 ONNX，再导出 ARM64 CPU 的量化文件。以相同的评测集复核量化后的排序。[ONNX 导出与量化](https://www.sbert.net/docs/sentence_transformer/usage/efficiency.html#onnx)

```python
from sentence_transformers import SentenceTransformer, export_dynamic_quantized_onnx_model

model = SentenceTransformer("trained-model", backend="onnx")
export_dynamic_quantized_onnx_model(
    model=model,
    quantization_config="arm64",
    model_name_or_path="trained-onnx",
)
```

## 安装模型包

将下面的 `quantized.onnx` 参数换成上一步的量化文件路径。使用从固定版本取得的 `tokenizer.json`。打包工具读取同目录的外部权重并合入 ONNX。图提供 `last_hidden_state` 时，工具会补齐 CLS 句向量和 L2 归一化输出。[BGE 官方分词器](https://huggingface.co/BAAI/bge-small-zh-v1.5/blob/7999e1d3359715c523056ef9478215996d62a620/tokenizer.json)

```sh
python tools/ox-pack-embedding.py \
  --model quantized.onnx \
  --tokenizer tokenizer.json \
  --name '个人记忆检索' \
  --output personal-memory.zip
```

合并后的 INT8 图最多 25 MiB。ZIP 最多 26 MiB。模型使用三个 `int64` 输入 `input_ids`、`attention_mask` 和 `token_type_ids`，支持可变输入长度，最多 512 token。句向量输出为 `float32 [1,512]`。

在 Ox 打开「记忆系统 → 向量模型 → BGE」，点「导入自定义模型 ZIP」并选择文件。应用校验清单和文件摘要，用当前设备的 CPU 执行推理验证。点按列表里的模型名称，等当前 Agent 的向量索引建立后，即可在「召回测试」中查看结果。改用官方 BGE 时，在同一页对官方模型点「使用此模型」。
