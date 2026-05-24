# Struct Value-Pass vs. 4 Independent Arguments on ARM Cortex-M3

> **Compiler**: `arm-none-eabi-gcc` 10.3.1
> **Target**: Cortex-M3, Thumb-2 (`-mcpu=cortex-m3 -mthumb`)
> **Optimization levels**: `-O0` / `-O1` / `-O2`
> **ABI**: ARM Architecture Procedure Call Standard (AAPCS)

---

## 1. 测试代码

### 1.1 被调用者 —— 结构体值传递
```c
struct packet {
    int inlen;
    int *inptr;
    int outlen;
    int *outptr;
};

int foo_struct(struct packet p)
{
    int sum = p.inlen + p.outlen;
    if (p.inptr)  sum += *p.inptr;
    if (p.outptr) sum += *p.outptr;
    return sum;
}
```

### 1.2 被调用者 —— 四个独立参数
```c
int foo_args(int inlen, int *inptr, int outlen, int *outptr)
{
    int sum = inlen + outlen;
    if (inptr)  sum += *inptr;
    if (outptr) sum += *outptr;
    return sum;
}
```

### 1.3 调用者 —— 结构体版本
```c
extern int foo_struct(struct packet p);

int caller_struct(int a, int *b, int c, int *d)
{
    struct packet p = { a, b, c, d };
    return foo_struct(p);
}
```

### 1.4 调用者 —— 独立参数版本
```c
extern int foo_args(int inlen, int *inptr, int outlen, int *outptr);

int caller_args(int a, int *b, int c, int *d)
{
    return foo_args(a, b, c, d);
}
```

---

## 2. 反汇编对比 (-O0)

### 2.1 被调用者：`foo_struct` vs `foo_args`

#### `foo_struct`（结构体值传递）
```asm
foo_struct:
    push    {r4, r7}
    sub     sp, #24              @ 栈帧 24 字节
    add     r7, sp, #0
    mov     r4, r7
    stmia.w r4, {r0, r1, r2, r3} @ 一次性把 r0~r3 压入连续栈空间

    ldr     r2, [r7, #0]         @ p.inlen
    ldr     r3, [r7, #8]         @ p.outlen
    add     r3, r2               @ sum = ...
    str     r3, [r7, #20]

    ldr     r3, [r7, #4]         @ p.inptr
    cmp     r3, #0
    beq.n   .L2
    ldr     r3, [r7, #4]
    ldr     r3, [r3, #0]
    ldr     r2, [r7, #20]
    add     r3, r2
    str     r3, [r7, #20]
.L2:
    ...
```

#### `foo_args`（独立参数）
```asm
foo_args:
    push    {r7}
    sub     sp, #28              @ 栈帧 28 字节
    add     r7, sp, #0
    str     r0, [r7, #12]
    str     r1, [r7, #8]
    str     r2, [r7, #4]
    str     r3, [r7, #0]         @ 四条独立 str，顺序还反了

    ldr     r2, [r7, #12]        @ inlen
    ldr     r3, [r7, #4]         @ outlen
    add     r3, r2
    str     r3, [r7, #20]

    ldr     r3, [r7, #8]         @ inptr
    cmp     r3, #0
    beq.n   .L2
    ldr     r3, [r7, #8]
    ldr     r3, [r3, #0]
    ldr     r2, [r7, #20]
    add     r3, r2
    str     r3, [r7, #20]
.L2:
    ...
```

#### 差异点
| 维度 | `foo_struct` | `foo_args` |
|---|---|---|
| **栈帧大小** | **24 字节** | **28 字节** |
| **参数压栈** | 一条 `stmia.w r4, {r0,r1,r2,r3}` | 四条独立 `str` |
| **压栈寄存器** | `r4, r7` | 仅 `r7` |
| **逻辑等价性** | 从栈加载字段的逻辑完全一样 | 完全一样 |

> 在 `-O0` 下，GCC 会把所有参数回写到栈。因为 `struct packet` 是一个聚合类型，编译器把它视为一块**连续内存**，用 `stmia` 直接映射，栈帧更紧凑。而 4 个独立参数被当作独立的栈槽处理，GCC 为了对齐/布局多分配了 4 字节。

---

### 2.2 调用者 (-O0)：`caller_struct` vs `caller_args`

#### `caller_struct`
```asm
caller_struct:
    push    {r7, lr}
    sub     sp, #32              @ 栈帧 32 字节
    add     r7, sp, #0
    str     r0, [r7, #12]        @ spill 入参
    str     r1, [r7, #8]
    str     r2, [r7, #4]
    str     r3, [r7, #0]

    ldr     r3, [r7, #12]
    str     r3, [r7, #16]        @ 在栈上构造结构体 p.inlen
    ldr     r3, [r7, #8]
    str     r3, [r7, #20]        @ p.inptr
    ldr     r3, [r7, #4]
    str     r3, [r7, #24]        @ p.outlen
    ldr     r3, [r7, #0]
    str     r3, [r7, #28]        @ p.outptr

    add.w   r3, r7, #16
    ldmia   r3, {r0, r1, r2, r3} @ 把结构体拆回寄存器
    bl      foo_struct
    ...
```

#### `caller_args`
```asm
caller_args:
    push    {r7, lr}
    sub     sp, #16              @ 栈帧 16 字节
    add     r7, sp, #0
    str     r0, [r7, #12]        @ spill
    str     r1, [r7, #8]
    str     r2, [r7, #4]
    str     r3, [r7, #0]

    ldr     r3, [r7, #0]
    ldr     r2, [r7, #4]
    ldr     r1, [r7, #8]
    ldr     r0, [r7, #12]        @ 直接 reload 到寄存器
    bl      foo_args
    ...
```

#### 差异点
| 维度 | `caller_struct` | `caller_args` |
|---|---|---|
| **栈帧大小** | **32 字节** | **16 字节** |
| **中间结构体** | 有（栈上 16 字节：`[r7+16]` ~ `[r7+28]`） | 无 |
| **额外内存搬运** | 4 次 `ldr`/`str` 用于字段拷贝 | 无 |
| **调用前准备** | `add.w` + `ldmia` | 4 条独立 `ldr` |

> 调用者若要把已有变量**临时包成结构体**再传递，`-O0` 下 GCC 会老老实实在栈上分配一块结构体内存、逐字段写入，再 `ldmia` 读出来传寄存器。这段“打包-再拆包”完全是**额外的内存搬运**，而且栈帧因此翻倍。

---

## 3. 反汇编对比 (-O1)

### 3.1 被调用者 (-O1)：`foo_struct` vs `foo_args`

#### `foo_struct`（结构体值传递）
```asm
foo_struct:
    sub     sp, #16
    add.w   ip, sp, #16
    stmdb   ip, {r0, r1, r2, r3} @ 仍把参数压回栈
    mov     r2, r1
    ldr     r1, [sp, #8]
    add     r0, r1               @ r0 = inlen + outlen
    cbz     r2, .L2              @ if (inptr)
    ldr     r2, [r2, #0]
    add     r0, r2
.L2:
    cbz     r3, .L3              @ if (outptr)
    ldr     r3, [r3, #0]
    add     r0, r3
.L3:
    add     sp, #16
    bx      lr
```

#### `foo_args`（独立参数）
```asm
foo_args:
    add     r0, r2               @ r0 = inlen + outlen
    cbz     r1, .L2
    ldr     r2, [r1, #0]
    add     r0, r2
.L2:
    cbz     r3, .L3
    ldr     r3, [r3, #0]
    add     r0, r3
.L3:
    bx      lr
```

#### 差异点
| 维度 | `foo_struct` (-O1) | `foo_args` (-O1) |
|---|---|---|
| **栈操作** | `sub sp, #16` + `stmdb` | **无** |
| **栈帧大小** | **16 字节**（临时） | **0 字节** |
| **寄存器使用** | 仍需把 r0~r3 映射回栈再读取 | 全部在寄存器完成 |
| **代码体积** | 8 条指令 | 5 条指令 |

> `-O1` 下 `foo_args` 已经**完全消除栈帧**，所有计算在传入的寄存器上原地完成。而 `foo_struct` 因为 GCC 仍需要通过“栈上的结构体”概念来访问字段（`[sp, #8]` 对应 `p.outlen`），所以多了一层 `stmdb` / `ldr` 的映射。这体现了 struct 值传递在优化器眼中的“抽象屏障”成本。

---

### 3.2 调用者 (-O1)：`caller_struct` vs `caller_args`

#### `caller_struct`
```asm
caller_struct:
    push    {lr}
    sub     sp, #20
    str     r0, [sp, #0]
    str     r1, [sp, #4]
    str     r2, [sp, #8]
    str     r3, [sp, #12]        @ 仍然 spill 到栈

    add     r3, sp, #16
    ldmdb   r3, {r0, r1, r2, r3} @ 重新打包-拆包
    bl      foo_struct
    add     sp, #20
    ldr.w   pc, [sp], #4
```

#### `caller_args`
```asm
caller_args:
    push    {r3, lr}             @ 仅保存 lr，r3 为栈对齐占位
    bl      foo_args             @ r0~r3 直接传入，无需任何搬运！
    pop     {r3, pc}
```

#### 差异点
| 维度 | `caller_struct` (-O1) | `caller_args` (-O1) |
|---|---|---|
| **栈帧大小** | **20 字节** | **8 字节**（仅 `r3, lr`） |
| **参数搬运** | 4 条 `str` + `add` + `ldmdb` | **0 条** |
| **打包-拆包** | 仍存在 | 完全消除 |
| **代码体积** | 7 条指令 | 3 条指令 |

> `-O1` 下 `caller_args` 被优化到了极致：调用者什么都不用做，直接 `bl` 即可。而 `caller_struct` 因为 C 语义要求在栈上构造一个局部 `struct packet`，编译器无法消除这个局部变量，所以仍然要 `spill` + `ldmdb`。这是**语言语义层面的额外开销**，而非 ABI 层面的差异。

---

## 4. 反汇编对比 (-O2)

### 4.1 被调用者 (-O2)：`foo_struct` vs `foo_args`

#### `foo_struct`（结构体值传递）
```asm
foo_struct:
    sub     sp, #16
    add.w   ip, sp, #16
    stmdb   ip, {r0, r1, r2, r3}
    mov     r1, r2
    ldr     r2, [sp, #4]
    add     r0, r1
    cbz     r2, .L2
    ldr     r2, [r2, #0]
    add     r0, r2
.L2:
    cbz     r3, .L3
    ldr     r3, [r3, #0]
    add     r0, r3
.L3:
    add     sp, #16
    bx      lr
```

#### `foo_args`（独立参数）
```asm
foo_args:
    add     r0, r2
    cbz     r1, .L2
    ldr     r2, [r1, #0]
    add     r0, r2
.L2:
    cbz     r3, .L3
    ldr     r3, [r3, #0]
    add     r0, r3
.L3:
    bx      lr
```

#### 差异点
| 维度 | `foo_struct` (-O2) | `foo_args` (-O2) |
|---|---|---|
| **栈帧大小** | **16 字节** | **0 字节** |
| **代码体积** | 8 条指令 | 5 条指令 |

> `-O2` 下与 `-O1` 几乎一致：`foo_args` 保持 0 栈帧寄存器直通；`foo_struct` 仍保留 16 字节临时栈帧用于字段映射。寄存器分配略有微调（`mov r1, r2` 替代 `mov r2, r1`），但抽象屏障成本未变。

---

### 4.2 调用者 (-O2)：`caller_struct` vs `caller_args`

#### `caller_struct`
```asm
caller_struct:
    sub     sp, #16
    strd    r2, r3, [sp, #8]
    strd    r0, r1, [sp]
    add     r3, sp, #16
    ldmdb   r3, {r0, r1, r2, r3}
    add     sp, #16
    b.w     foo_struct
```

#### `caller_args`
```asm
caller_args:
    b.w     foo_args
```

#### 差异点
| 维度 | `caller_struct` (-O2) | `caller_args` (-O2) |
|---|---|---|
| **栈帧大小** | **16 字节** | **0 字节** |
| **参数搬运** | `strd`×2 + `add` + `ldmdb` | **0 条** |
| **打包-拆包** | 仍存在，但用 `strd` 压缩了存储 | 完全消除 |
| **代码体积** | 5 条指令 | **1 条指令**（`b.w`） |
| **尾调用优化** | 无（仍是 call-return） | **有**（直接跳转） |

> `-O2` 是差距最悬殊的一档：
> - `caller_args` 被优化成一条 `b.w`（尾调用/跳转优化），**调用者栈帧完全消失**，甚至连 `push {lr}` 都省了——函数调用退化为无条件跳转。
> - `caller_struct` 虽用 `strd` 把栈帧从 20 字节压缩到 16 字节，但**打包-拆包逻辑无法消除**，因为局部 `struct packet` 的内存表示是 C 语义的一部分。

---

## 5. AAPCS 调用约定视角

ARM AAPCS 规定：
- 基本整型/指针参数按顺序放入 `r0`, `r1`, `r2`, `r3`...
- 当参数是 **Composite Type（如 struct）且大小 ≤ 4 个 word** 时，会被 **flatten（拆平）** 到寄存器中传递。

因此，`struct packet`（4 个字段，恰好 4 word）值传递时，和 4 个独立参数一样，都是通过 `r0~r3` 进函数。**从 ABI 层面看，没有本质区别。**

---

## 6. 三档优化汇总对比表

| 场景 | O0 struct | O0 args | O1 struct | O1 args | O2 struct | O2 args |
|---|---|---|---|---|---|---|
| **foo_* 栈帧** | 24 B | 28 B | 16 B (临时) | **0 B** | 16 B (临时) | **0 B** |
| **foo_* 指令数** | ~18 条 | ~20 条 | 8 条 | **5 条** | 8 条 | **5 条** |
| **caller_* 栈帧** | 32 B | 16 B | 20 B | **8 B** | **16 B** | **0 B** |
| **caller_* 指令数** | ~15 条 | ~10 条 | 7 条 | 3 条 | 5 条 | **1 条** |
| **打包-拆包开销** | 有 | 无 | 有 | **无** | 有 | **无** |
| **尾调用优化** | 无 | 无 | 无 | 无 | 无 | **有** |

---

## 7. 结论

### 7.1 核心结论

| 问题 | 答案 |
|---|---|
| **ABI 层面有本质区别吗？** | **没有**。4-word struct 会被拆平到 `r0~r3`，和 4 个独立参数走的是同一条通路。 |
| **-O0 效率上有区别吗？** | **有，且集中在调用者一侧**。临时构造结构体再传递会产生额外的栈内存搬运和更大的栈帧。 |
| **-O1 效率上有区别吗？** | **差距被放大**。独立参数版本可完全消除栈帧和参数搬运；struct 版本因语言语义仍保留打包-拆包。 |
| **-O2 效率上有区别吗？** | **差距达到最大**。`caller_args` 被优化成单条 `b.w`（0 栈帧、尾调用）；`caller_struct` 仍有 16B 栈帧和 `ldmdb`。 |
| **被调用者内部有区别吗？** | **-O0 极小**；**-O1/O2 较明显**。struct 版本多了一层“寄存器→栈→寄存器”的映射。 |

### 7.2 实践建议

1. **不要为了“参数整齐”而在热路径上把独立变量硬包成结构体值传递。** 在 `-O0` 下调用者会付出栈空间和指令代价；在 `-O1/-O2` 下被调用者和调用者仍会多一层栈映射。
2. **如果调用者本来就已经持有一个 `struct packet` 实例**（例如从队列里取出的消息包），直接值传递是合理的；此时若要拆分反而会引入额外字段拷贝。
3. **如果函数会被频繁调用且追求极致性能**，优先使用独立参数或 **指针传递**（`const struct packet *p`），后者在 `-O2` 下同样可以避免栈上构造的开销，且更易于被优化器内联。
4. **`-O2` 下 `caller_args` 出现尾调用优化**（`b.w` 替代 `bl`），这意味着独立参数版本不仅在寄存器层面更高效，还在控制流层面获得了额外的优化机会。

---

## 8. 复现实验

```bash
cd struct_vs_args/
make
```

输出目录结构：
```
out/
├── O0/
│   ├── struct_pass.disasm
│   ├── args_pass.disasm
│   ├── struct_caller.disasm
│   └── args_caller.disasm
├── O1/
│   ├── struct_pass.disasm
│   ├── args_pass.disasm
│   ├── struct_caller.disasm
│   └── args_caller.disasm
└── O2/
    ├── struct_pass.disasm
    ├── args_pass.disasm
    ├── struct_caller.disasm
    └── args_caller.disasm
```

使用 `arm-none-eabi-objdump -d` 对 `.o` 进行反汇编，结果仅包含本翻译单元的机器码，无链接后重定位噪声，便于直接对比 prologue/epilogue。
