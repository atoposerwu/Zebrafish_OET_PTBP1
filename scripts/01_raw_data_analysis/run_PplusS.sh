#!/bin/bash
#-----------SLURM Parameters--------
#SBATCH -p normal
#SBATCH -N 1
#SBATCH -n 1
#SBATCH --cpus-per-task=8
#SBATCH --mem=32g
#SBATCH --mail-user=sijie3@illinois.edu
#SBATCH --mail-type=ALL
#SBATCH -J Merge_PplusS_ZF_PTBP1
#SBATCH -o Merge_PplusS_%j.out
#SBATCH -e Merge_PplusS_%j.err

set -euo pipefail

# ----------------Load Modules--------------------
module load SAMtools

# ----------------Set Directories-----------------
PROJECT_DIR="/home/n-z/sijie3/data/ZF_PTBP1/data_Nov2026"

BAM_DIR="${PROJECT_DIR}/5_HISAT2"
OUT_DIR="${PROJECT_DIR}/6_rMATS/pooled_PplusS"

mkdir -p "${OUT_DIR}"

# ----------------Set Threads---------------------
THREADS=8

# ----------------Initialize Counters-------------
COMPLETED=0
SKIPPED=0
FAILED=0

shopt -s nullglob

echo "======================================"
echo "Starting P+S BAM merging"
echo "Start time: $(date)"
echo "Threads: ${THREADS}"
echo "Output directory: ${OUT_DIR}"
echo "======================================"

# ----------------Process Samples-----------------
for genotype in brb ctl; do

    for stage in oo 256cell; do

        for rep in 1 2 3 4; do

            SAMPLE="${genotype}_${stage}_rep${rep}"

            echo "======================================"
            echo "Processing sample: ${SAMPLE}"
            echo "======================================"

            # Locate pellet and supernatant BAM files
            P_FILES=(
                "${BAM_DIR}/${genotype}_${stage}_p${rep}_"*/*_sorted.bam
            )

            S_FILES=(
                "${BAM_DIR}/${genotype}_${stage}_s${rep}_"*/*_sorted.bam
            )

            # Verify that exactly one BAM exists per fraction
            if [[ ${#P_FILES[@]} -ne 1 || ${#S_FILES[@]} -ne 1 ]]; then

                echo "ERROR: Missing or ambiguous BAM files for ${SAMPLE}"
                echo "Pellet matches: ${#P_FILES[@]}"
                echo "Supernatant matches: ${#S_FILES[@]}"

                FAILED=$((FAILED + 1))
                continue
            fi

            P_BAM="${P_FILES[0]}"
            S_BAM="${S_FILES[0]}"

            OUT_BAM="${OUT_DIR}/${SAMPLE}_PplusS.bam"
            BAM_INDEX="${OUT_BAM}.bai"
            FLAGSTAT="${OUT_DIR}/${SAMPLE}_PplusS_flagstat.txt"

            echo "Pellet BAM: ${P_BAM}"
            echo "Supernatant BAM: ${S_BAM}"

            # ----------------Check Existing Output----------
            if [[ -s "${OUT_BAM}" && -s "${BAM_INDEX}" ]]; then

                if samtools quickcheck -q "${OUT_BAM}"; then

                    echo "SKIPPING: Valid merged BAM and index already exist."

                    SKIPPED=$((SKIPPED + 1))
                    continue
                fi
            fi

            # ----------------Check Input BAM Files----------
            if ! samtools quickcheck -v "${P_BAM}" "${S_BAM}"; then

                echo "ERROR: Input BAM integrity check failed for ${SAMPLE}"

                FAILED=$((FAILED + 1))
                continue
            fi

            # ----------------Check Sorting------------------
            P_SORT=$(samtools view -H "${P_BAM}" | grep '^@HD' || true)
            S_SORT=$(samtools view -H "${S_BAM}" | grep '^@HD' || true)

            if [[ "${P_SORT}" != *"SO:coordinate"* ||
                  "${S_SORT}" != *"SO:coordinate"* ]]; then

                echo "ERROR: Input BAM files are not declared coordinate-sorted."
                echo "Pellet header: ${P_SORT}"
                echo "Supernatant header: ${S_SORT}"

                FAILED=$((FAILED + 1))
                continue
            fi

            # ----------------Check Reference Order----------
            P_REF="${OUT_DIR}/${SAMPLE}_P_reference.tmp"
            S_REF="${OUT_DIR}/${SAMPLE}_S_reference.tmp"

            samtools view -H "${P_BAM}" | grep '^@SQ' > "${P_REF}"
            samtools view -H "${S_BAM}" | grep '^@SQ' > "${S_REF}"

            if ! cmp -s "${P_REF}" "${S_REF}"; then

                echo "ERROR: Reference sequence headers differ for ${SAMPLE}"

                rm -f "${P_REF}" "${S_REF}"

                FAILED=$((FAILED + 1))
                continue
            fi

            rm -f "${P_REF}" "${S_REF}"

            # ----------------Merge BAM Files----------------
            echo "Merging P and S fractions..."
            echo "Start time: $(date)"

            # Merge coordinate-sorted BAM files without re-sorting
            if ! samtools merge \
                -@ "${THREADS}" \
                -f \
                -o "${OUT_BAM}" \
                "${P_BAM}" \
                "${S_BAM}"; then

                echo "ERROR: BAM merging failed for ${SAMPLE}"

                rm -f "${OUT_BAM}" "${BAM_INDEX}"

                FAILED=$((FAILED + 1))
                continue
            fi

            # ----------------Verify Merged BAM--------------
            if ! samtools quickcheck -v "${OUT_BAM}"; then

                echo "ERROR: Merged BAM integrity check failed."

                rm -f "${OUT_BAM}" "${BAM_INDEX}"

                FAILED=$((FAILED + 1))
                continue
            fi

            # ----------------Check Output Sorting-----------
            SORT_HEADER=$(samtools view -H "${OUT_BAM}" | grep '^@HD' || true)

            if [[ "${SORT_HEADER}" != *"SO:coordinate"* ]]; then

                echo "ERROR: Merged BAM is not declared coordinate-sorted."

                FAILED=$((FAILED + 1))
                continue
            fi

            echo "Merged BAM sorting: ${SORT_HEADER}"

            # ----------------Generate BAM Index-------------
            echo "Generating BAM index..."

            if ! samtools index \
                -@ "${THREADS}" \
                "${OUT_BAM}"; then

                echo "ERROR: BAM indexing failed for ${SAMPLE}"

                FAILED=$((FAILED + 1))
                continue
            fi

            # ----------------Generate Alignment Statistics--
            echo "Generating flagstat..."

            if ! samtools flagstat \
                -@ "${THREADS}" \
                "${OUT_BAM}" \
                > "${FLAGSTAT}"; then

                echo "ERROR: Flagstat failed for ${SAMPLE}"

                FAILED=$((FAILED + 1))
                continue
            fi

            COMPLETED=$((COMPLETED + 1))

            echo "Completed sample: ${SAMPLE}"
            echo "End time: $(date)"

        done
    done
done

# ----------------Summary-------------------------
echo "======================================"
echo "P+S BAM Merge Summary"
echo "======================================"
echo "Expected samples: 16"
echo "Newly completed: ${COMPLETED}"
echo "Previously completed and skipped: ${SKIPPED}"
echo "Failed: ${FAILED}"
echo "Finished at: $(date)"
echo "======================================"

if [[ ${FAILED} -gt 0 ]]; then
    exit 1
fi

